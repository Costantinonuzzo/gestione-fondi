import 'dart:convert';
import 'dart:io';

import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

/// Scarica il testo di [url], null se non ci riesce (offline, errore).
typedef Scaricatore = Future<String?> Function(Uri url);

/// Cambi della BCE salvati su questo dispositivo (tabella impostazioni) e
/// aggiornati dal sito della BCE quando sono vecchi di piu' di sei ore.
/// Offline si usano quelli salvati.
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
  Future<TabellaCambi?> tabella() async {
    final adesso = oggi();
    final s = _memoria ??= await salvata();
    if (s != null && s.scaricata != null && adesso.difference(s.scaricata!) < _validita) return s;
    if (_ultimoTentativo != null && adesso.difference(_ultimoTentativo!) < _pausaDopoErrore) return s;
    _ultimoTentativo = adesso;
    final ultima = s?.ultimaData;
    final daCapo = ultima == null || adesso.difference(ultima).inDays > _giorniSenzaCambi;
    final xml = await _scarica(Uri.parse(daCapo ? urlCambiBce90Giorni : urlCambiBceOggi));
    if (xml == null) return s;
    try {
      final nuova = TabellaCambi.daXmlBce(xml, scaricata: adesso);
      final tutta = (s ?? TabellaCambi.vuota()).unisci(nuova).soloUltimi(_giorniTenuti);
      await salva(tutta);
      _ultimoTentativo = null;
      return tutta;
    } on FormatException {
      return s;
    }
  }

  /// Tasso (unita' di [valuta] per 1 €) e giorno della quotazione per [data].
  Future<(double, DateTime)?> quotazione(String valuta, {DateTime? data}) async =>
      (await tabella())?.quotazione(valuta, data: data ?? oggi());

  /// Scarica con il client HTTP di sistema, 15 secondi al massimo.
  static Future<String?> scaricaHttp(Uri url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final richiesta = await client.getUrl(url);
      final risposta = await richiesta.close().timeout(const Duration(seconds: 15));
      if (risposta.statusCode != 200) return null;
      return await risposta.transform(utf8.decoder).join();
    } catch (_) {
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
