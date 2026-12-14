// Banco di prova comune (generato dividendo archivio_test.dart): database, finti, aiuti.
// I test importano tutto_archivio.dart.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:gestione_fondi/dati/aggiornamenti.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:gestione_fondi/dati/blocco.dart';
import 'package:gestione_fondi/dati/notifiche.dart';
import 'package:gestione_fondi/dati/schema.dart';
import 'package:gestione_fondi/dati/scontrini.dart';
import 'package:gestione_fondi/dati/sincronizzazione.dart';
import 'package:gestione_fondi/dati/widget_home.dart';
import 'package:powersync/powersync.dart';


import 'package:gestione_fondi/dati/segnalazioni.dart';

/// Registra le scritture che andrebbero a Supabase; puo' simulare errori.
class ScrittoreFinto implements ScrittoreRemoto {
  final chiamate = <String>[];
  final valori = <String, List<Map<String, dynamic>>>{};
  Object? Function(String tabella, Map<String, dynamic>? valori)? errore;

  void _forse(String tabella, Map<String, dynamic>? valori) {
    final e = errore?.call(tabella, valori);
    if (e != null) throw e;
  }

  @override
  Future<void> upsert(String tabella, Map<String, dynamic> valori) async {
    _forse(tabella, valori);
    chiamate.add('upsert $tabella');
    (this.valori[tabella] ??= []).add(valori);
  }

  @override
  Future<void> aggiorna(String tabella, String id, Map<String, dynamic> valori) async {
    _forse(tabella, valori);
    chiamate.add('aggiorna $tabella ${valori.keys.toList()..sort()}');
  }

  @override
  Future<void> elimina(String tabella, String id) async {
    _forse(tabella, null);
    chiamate.add('elimina $tabella');
  }
}

/// Storage finto per gli scontrini.
class StorageFinto implements ArchivioFileRemoto {
  final file = <String, Uint8List>{};
  Object? errore;

  @override
  Future<void> carica(String percorso, Uint8List byte, String mime) async {
    if (errore != null) throw errore!;
    file[percorso] = byte;
  }

  @override
  Future<Uint8List> scarica(String percorso) async {
    if (errore != null) throw errore!;
    return file[percorso] ?? (throw StateError('non trovato'));
  }

  @override
  Future<void> elimina(String percorso) async {
    if (errore != null) throw errore!;
    file.remove(percorso);
  }
}

/// Impronta finta.
class BiometriaFinta implements Biometria {
  var esito = EsitoBiometria.riuscita;
  var chiamate = 0;

  @override
  String get nome => 'l\'impronta';

  @override
  Future<bool> disponibile() async => true;

  @override
  Future<EsitoBiometria> verifica(String motivo) async {
    chiamate++;
    return esito;
  }
}

/// Notifiche finte: registra cosa verrebbe mostrato o programmato.
class CanaleFinto implements CanaleNotifiche {
  CanaleFinto({required this.programmabile});

  @override
  final bool programmabile;
  final mostrate = <String>[];
  var programmate = <Promemoria>[];

  @override
  Future<void> inizializza() async {}

  @override
  Future<bool> chiediPermesso() async => true;

  @override
  Future<void> mostra(int id, String titolo, String testo, {bool avviso = false}) async =>
      mostrate.add('$titolo | $testo');

  @override
  Future<void> programma(List<Promemoria> promemoria) async => programmate = promemoria;
}

/// Versioni finte: risponde con [ultima] (null = non raggiungibile) e conta le letture.
class FonteFinta implements FonteVersioni {
  FonteFinta(this.numero);
  int? numero;
  var letture = 0;

  @override
  Future<VersioneDisponibile?> ultima() async {
    letture++;
    final n = numero;
    return n == null ? null : VersioneDisponibile(n, Uri.parse('https://github.com/esempio/releases/tag/build-$n'));
  }
}

var movimentiCorrenti = <VoceMovimento>[];

late Directory cartella;
late PowerSyncDatabase db;
late Archivio archivio;
const utente = '11111111-1111-1111-1111-111111111111';
final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
final esito = leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']);

/// Lo spazio personale nasce sul server e arriva con la sincronizzazione:
/// qui lo simuliamo scrivendolo direttamente e svuotando la coda di invio.
Future<String> spazioPersonale() async {
  const id = '99999999-0000-0000-0000-000000000001';
  await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
    id,
    utente,
  ]);
  await inviaModifiche(db, ScrittoreFinto());
  return id;
}

/// Da chiamare all'inizio di main(): database nuovo per ogni test.
void preparaBanco() {
  setUp(() async {
    cartella = await Directory.systemTemp.createTemp('archivio_test');
    db = PowerSyncDatabase(schema: schema, path: '${cartella.path}/prova.db');
    await db.initialize();
    archivio = Archivio(db, utenteId: () => utente);
  });
  tearDown(() async {
    await db.close();
    await cartella.delete(recursive: true);
  });
}

/// Raccoglie quello che l'app manderebbe al widget della Home.
class SchermoFinto implements SchermoWidget {
  final _arrivati = <DatiWidget>[];
  final _attese = <(bool Function(DatiWidget), Completer<DatiWidget>)>[];

  @override
  Future<void> mostra(DatiWidget dati) async {
    _arrivati.add(dati);
    for (final a in [..._attese]) {
      if (a.$1(dati)) {
        _attese.remove(a);
        a.$2.complete(dati);
      }
    }
  }

  /// Il primo dato (gia' arrivato o in arrivo) che rispetta [dove].
  Future<DatiWidget> prossimo({bool Function(DatiWidget)? dove}) {
    final prova = dove ?? (_) => true;
    for (final d in _arrivati) {
      if (prova(d)) {
        _arrivati.clear();
        return Future.value(d);
      }
    }
    _arrivati.clear();
    final c = Completer<DatiWidget>();
    _attese.add((prova, c));
    return c.future.timeout(const Duration(seconds: 10));
  }
}

/// Uno stato della sincronizzazione costruito a mano per i test (PowerSync non
/// offre un costruttore pubblico: il copyWith e' deprecato).
// ignore: invalid_use_of_internal_member
SyncStatus statoFinto({bool connected = false, Object? uploadError, Object? downloadError}) => SyncStatus(
  connected: connected,
  connecting: false,
  lastSyncedAt: null,
  downloadProgress: null,
  downloading: false,
  uploading: false,
  downloadError: downloadError,
  uploadError: uploadError,
  priorityStatusEntries: const [],
  streamSubscriptions: null,
  lastAppliedCheckpoint: null,
);

/// Tabella "segnalazioni" finta: tiene le righe o lancia [errore].
class ScrittoreSegnalazioniFinto implements ScrittoreSegnalazioni {
  final righe = <Map<String, dynamic>>[];
  Object? errore;

  @override
  Future<void> inserisci(Map<String, dynamic> riga) async {
    if (errore != null) throw errore!;
    righe.add(riga);
  }
}
