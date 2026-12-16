import 'dart:convert';
import 'dart:io';

import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';
import 'registro.dart';

/// Scarica il testo di [url], null se non ci riesce (offline, errore).
typedef Scaricatore = Future<String?> Function(Uri url);

/// Cambi della BCE salvati su questo dispositivo (tabella impostazioni) e
/// aggiornati dal sito della BCE quando sono vecchi di piu' di sei ore; se la
/// BCE non risponde, gli stessi cambi da Frankfurter. Offline si usano quelli salvati.
class ArchivioCambi {
  ArchivioCambi(this.archivio, {Scaricatore? scarica, DateTime Function()? oggi})
    : _scarica = scarica ?? scaricaHttp,
      oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final Scaricatore _scarica;
  final DateTime Function() oggi;

  static const chiave = 'cambi_bce';
  static const _validita = Duration(hours: 6);
  static const _pausaDopoErrore = Duration(minutes: 10);
  static const _giorniTenuti = 400;

  /// Oltre questi giorni senza cambi nuovi il file di oggi non basta: mancherebbero i
  /// giorni in mezzo (una spesa datata in quel periodo userebbe un cambio vecchio).
  static const _giorniSenzaCambi = 4;

  TabellaCambi? _memoria;
  DateTime? _ultimoTentativo;

  Future<TabellaCambi?> salvata() async {
    final r = await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [chiave]);
    final testo = r?['valore'];
    if (testo is! String || testo.isEmpty) return null;
    try {
      return TabellaCambi.daJson(jsonDecode(testo));
    } on FormatException {
      return null;
    }
  }

  Future<void> salva(TabellaCambi t) async {
    _memoria = t;
    await archivio.db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [chiave]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
        chiave,
        jsonEncode(t.comeJson()),
      ]);
    });
  }

  /// La tabella dei cambi: quella salvata se e' fresca, altrimenti aggiornata
  /// dalla BCE (gli ultimi 90 giorni la prima volta, poi solo l'ultimo giorno).
  /// Dopo un errore si riprova solo dopo qualche minuto, a meno di [forza]
  /// (l'utente ha premuto "Usa il cambio BCE di oggi").
  Future<TabellaCambi?> tabella({bool forza = false}) async {
    final adesso = oggi();
    final s = _memoria ??= await salvata();
    if (s != null && s.scaricata != null && adesso.difference(s.scaricata!) < _validita) return s;
    if (!forza && _ultimoTentativo != null && adesso.difference(_ultimoTentativo!) < _pausaDopoErrore) return s;
    _ultimoTentativo = adesso;
    final ultima = s?.ultimaData;
    final daCapo = ultima == null || adesso.difference(ultima).inDays > _giorniSenzaCambi;
    final nuova =
        await _dallaBce(daCapo ? urlCambiBce90Giorni : urlCambiBceOggi, adesso) ??
        await _dallaRiserva(daCapo ? DateTime(adesso.year, adesso.month, adesso.day - 95) : ultima, adesso);
    if (nuova == null) return s;
    final tutta = (s ?? TabellaCambi.vuota()).unisci(nuova).soloUltimi(_giorniTenuti);
    await salva(tutta);
    _ultimoTentativo = null;
    return tutta;
  }

  Future<TabellaCambi?> _dallaBce(String url, DateTime adesso) async {
    final xml = await _scarica(Uri.parse(url));
    if (xml == null) return null;
    try {
      return TabellaCambi.daXmlBce(xml, scaricata: adesso);
    } on FormatException catch (e) {
      Registro.avviso('Cambi BCE non letti: il file della BCE non ha quotazioni', e);
      return null;
    }
  }

  /// Gli stessi cambi BCE da Frankfurter, se il sito della BCE non ha risposto.
  Future<TabellaCambi?> _dallaRiserva(DateTime dal, DateTime adesso) async {
    final testo = await _scarica(Uri.parse(urlCambiRiservaDal(dal)));
    if (testo == null) return null;
    try {
      return TabellaCambi.daJsonRiserva(jsonDecode(testo), scaricata: adesso);
    } on FormatException catch (e) {
      Registro.avviso('Cambi di riserva non letti', e);
      return null;
    }
  }

  /// Tasso (unita' di [valuta] per 1 €) e giorno della quotazione per [data].
  Future<(double, DateTime)?> quotazione(String valuta, {DateTime? data, bool forza = false}) async =>
      (await tabella(forza: forza))?.quotazione(valuta, data: data ?? oggi());

  /// Scarica con il client HTTP di sistema, 15 secondi al massimo.
  static Future<String?> scaricaHttp(Uri url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      // senza un nome il sito della BCE puo' rifiutare la richiesta come un robot
      ..userAgent = 'Contadue (app di gestione spese; cambi di riferimento BCE)';
    try {
      final richiesta = await client.getUrl(url);
      richiesta.headers.set(HttpHeaders.acceptHeader, 'application/xml, text/xml, application/json, */*');
      final risposta = await richiesta.close().timeout(const Duration(seconds: 15));
      if (risposta.statusCode != 200) {
        Registro.avviso('Cambi non scaricati: risposta ${risposta.statusCode} da ${url.host}');
        return null;
      }
      return await risposta.transform(utf8.decoder).join();
    } catch (e) {
      Registro.avviso('Cambi non scaricati da ${url.host}', e);
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

/// "1 € = 1,0812 USD (BCE 10/12)".
String descriviCambio(double tasso, DateTime giorno, String valuta) =>
    '1 € = ${testoCambio(tasso)} $valuta (BCE ${giorno.day}/${giorno.month})';

/// 1.0812 -> "1,0812"; 168.45 -> "168,45".
String testoCambio(double cambio) => cambio
    .toStringAsFixed(4)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '')
    .replaceAll('.', ',');
