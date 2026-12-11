import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Una riga del registro.
class VoceRegistro {
  const VoceRegistro({required this.quando, required this.grave, required this.messaggio, this.dettagli});

  final DateTime quando;

  /// true = errore, false = avviso (qualcosa non e' andato ma l'app ha proseguito).
  final bool grave;
  final String messaggio;
  final String? dettagli;

  Map<String, Object?> comeJson() => {
    'quando': quando.toUtc().toIso8601String(),
    'grave': grave,
    'messaggio': messaggio,
    'dettagli': ?dettagli,
  };

  static VoceRegistro? daJson(Object? j) {
    if (j is! Map) return null;
    final quando = DateTime.tryParse('${j['quando']}');
    if (quando == null) return null;
    return VoceRegistro(
      quando: quando.toLocal(),
      grave: j['grave'] == true,
      messaggio: '${j['messaggio'] ?? ''}',
      dettagli: j['dettagli'] as String?,
    );
  }
}

/// Registro degli errori dell'app, solo su questo dispositivo: un file di testo
/// nella cartella dei dati dell'app, con le ultime [massimo] righe. Serve per
/// capire cosa e' andato storto: dal Profilo si copia e si manda a chi aiuta.
class Registro {
  Registro._();

  static const massimo = 300;
  static File? _file;
  static final _voci = <VoceRegistro>[];
  static int _righeNelFile = 0;

  /// Cambia a ogni nuova riga (per aggiornare lo schermo).
  static final cambiamenti = ValueNotifier<int>(0);

  /// Legge il registro salvato e scrive le prossime righe in [cartella].
  static Future<void> avvia(Directory cartella) async {
    final file = File('${cartella.path}${Platform.pathSeparator}registro_errori.jsonl');
    _file = file;
    try {
      if (!await file.exists()) return;
      final righe = await file.readAsLines();
      _righeNelFile = righe.length;
      final lette = <VoceRegistro>[];
      for (final r in righe) {
        try {
          if (VoceRegistro.daJson(jsonDecode(r)) case final v?) lette.add(v);
        } on FormatException {
          // riga rovinata: si salta
        }
      }
      _voci
        ..insertAll(0, lette)
        ..removeRange(0, _voci.length > massimo ? _voci.length - massimo : 0);
      cambiamenti.value++;
    } catch (e) {
      debugPrint('Registro non letto: $e');
    }
  }

  /// Solo per i test: dimentica tutto e non scrive piu' su file.
  @visibleForTesting
  static void azzera() {
    _file = null;
    _ultimaRete = null;
    _voci.clear();
    _righeNelFile = 0;
  }

  /// Le righe, dalla piu' recente.
  static List<VoceRegistro> get voci => _voci.reversed.toList();

  /// Errori degli ultimi [giorni] giorni.
  static int erroriRecenti({int giorni = 7, DateTime? adesso}) {
    final da = (adesso ?? DateTime.now()).subtract(Duration(days: giorni));
    return _voci.where((v) => v.grave && v.quando.isAfter(da)).length;
  }

  static void errore(String messaggio, [Object? errore, StackTrace? pila]) =>
      _conRete(messaggio, errore) ? null : _aggiungi(true, messaggio, errore, pila);

  static void avviso(String messaggio, [Object? errore, StackTrace? pila]) =>
      _conRete(messaggio, errore) ? null : _aggiungi(false, messaggio, errore, pila);

  /// Ogni quanto annotare che manca la connessione (senza rete l'app riprova
  /// di continuo: 300 righe uguali nasconderebbero gli errori veri).
  static const pausaRete = Duration(minutes: 30);
  static DateTime? _ultimaRete;

  /// Gli errori di rete diventano un solo avviso ogni [pausaRete]: l'app
  /// funziona anche senza internet e si rimette in pari da sola.
  static bool _conRete(String messaggio, Object? errore) {
    if (errore == null || !erroreDiRete(errore)) return false;
    final adesso = DateTime.now();
    final ultima = _ultimaRete;
    if (ultima != null && adesso.difference(ultima) < pausaRete) return true;
    _ultimaRete = adesso;
    _aggiungi(false, 'Senza connessione: $messaggio', errore, null);
    return true;
  }

  static void _aggiungi(bool grave, String messaggio, Object? errore, StackTrace? pila) {
    final dettagli = [
      if (errore != null) _accorcia('$errore', 1500),
      if (pila != null) pila.toString().split('\n').where((r) => r.trim().isNotEmpty).take(15).join('\n'),
    ].join('\n');
    debugPrint('$messaggio${errore == null ? '' : ': $errore'}');
    final voce = VoceRegistro(
      quando: DateTime.now(),
      grave: grave,
      messaggio: messaggio,
      dettagli: dettagli.isEmpty ? null : dettagli,
    );
    _voci.add(voce);
    if (_voci.length > massimo) _voci.removeRange(0, _voci.length - massimo);
    cambiamenti.value++;
    _scrivi(voce);
  }

  static String _accorcia(String s, int n) => s.length <= n ? s : '${s.substring(0, n)}…';

  static void _scrivi(VoceRegistro voce) {
    final file = _file;
    if (file == null) return;
    try {
      if (_righeNelFile >= massimo * 2) {
        // il file non cresce all'infinito: si riscrive con le ultime righe
        file.writeAsStringSync(_voci.map((v) => '${jsonEncode(v.comeJson())}\n').join(), flush: true);
        _righeNelFile = _voci.length;
      } else {
        file.writeAsStringSync('${jsonEncode(voce.comeJson())}\n', mode: FileMode.append, flush: true);
        _righeNelFile++;
      }
    } catch (e) {
      debugPrint('Registro non scritto: $e');
    }
  }

  static Future<void> svuota() async {
    _voci.clear();
    _righeNelFile = 0;
    cambiamenti.value++;
    try {
      final file = _file;
      if (file != null && await file.exists()) await file.delete();
    } catch (e) {
      debugPrint('Registro non cancellato: $e');
    }
  }

  /// Testo da copiare e mandare: versione, sistema e le ultime righe.
  static String rapporto({required int versione, int righe = 40, DateTime? adesso}) {
    String due(int n) => n.toString().padLeft(2, '0');
    String data(DateTime d) => '${due(d.day)}/${due(d.month)}/${d.year} ${due(d.hour)}:${due(d.minute)}';
    final sistema = kIsWeb ? 'web' : '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    final elenco = voci.take(righe).toList();
    return [
      'Gestione Fondi ${versione > 0 ? 'versione $versione' : 'di sviluppo'} · $sistema',
      'Registro del ${data(adesso ?? DateTime.now())}: ${elenco.isEmpty ? 'nessuna riga' : '${elenco.length} righe'}',
      for (final v in elenco) ...[
        '',
        '[${data(v.quando)}] ${v.grave ? 'ERRORE' : 'avviso'}: ${v.messaggio}',
        if (v.dettagli != null) v.dettagli!,
      ],
    ].join('\n');
  }
}

/// Internet assente o server irraggiungibile (non e' un guasto dell'app).
bool erroreDiRete(Object errore) {
  if (errore is SocketException || errore is TimeoutException || errore is HttpException) return true;
  final testo = '${errore.runtimeType} $errore';
  return const [
    'SocketException',
    'Failed host lookup',
    'ClientException',
    'AuthRetryableFetchException',
    'Connection refused',
    'Connection reset',
    'Connection closed',
    'Network is unreachable',
    'Network unreachable',
    'No address associated with hostname',
    'Connection timed out',
    'Software caused connection abort',
    'Broken pipe',
    'HandshakeException',
    'FunctionsFetchException',
  ].any(testo.contains);
}
