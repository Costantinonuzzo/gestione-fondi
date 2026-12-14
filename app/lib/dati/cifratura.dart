import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:powersync/powersync.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'registro.dart';

/// Cifratura del database locale.
///
/// Il file `gestione_fondi.db` contiene tutti i movimenti: senza cifratura
/// chi ha accesso al disco (telefono rubato, PC condiviso, backup del sistema)
/// li legge anche se l'app e' bloccata col PIN. Il database e' quindi cifrato
/// con SQLite3MultipleCiphers (AES-256, schema compatibile con SQLCipher) e la
/// chiave sta nel portachiavi del sistema: Keystore su Android, Keychain su
/// iPhone e Mac, DPAPI su Windows.
///
/// Chi aveva gia' l'app ha un database in chiaro: al primo avvio viene cifrato
/// sul posto, senza perdere nulla (nemmeno le modifiche non ancora inviate).

/// Dove si conserva la chiave del database.
abstract interface class CustodeChiave {
  Future<String?> leggi();
  Future<void> scrivi(String chiave);
}

/// La chiave nel portachiavi del sistema operativo.
class CustodeChiaveSistema implements CustodeChiave {
  CustodeChiaveSistema([FlutterSecureStorage? archivio])
    : _archivio =
          archivio ??
          const FlutterSecureStorage(
            // leggibile anche dal lavoro in sfondo, ma solo su questo dispositivo
            iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
            mOptions: MacOsOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
          );

  final FlutterSecureStorage _archivio;
  static const _nome = 'chiave_database';

  @override
  Future<String?> leggi() => _archivio.read(key: _nome);

  @override
  Future<void> scrivi(String chiave) => _archivio.write(key: _nome, value: chiave);
}

/// Chiave nuova: 32 byte casuali in esadecimale (256 bit).
String nuovaChiave([Random? casuale]) {
  final r = casuale ?? Random.secure();
  return List.generate(32, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Com'e' il file del database sul disco.
enum StatoFile { assente, inChiaro, cifrato }

/// Un database SQLite in chiaro comincia sempre con "SQLite format 3\0";
/// uno cifrato sembra rumore casuale. Un file vuoto conta come assente.
StatoFile statoFile(String percorso) {
  final f = File(percorso);
  if (!f.existsSync() || f.lengthSync() == 0) return StatoFile.assente;
  final testa = Uint8List(16);
  final apri = f.openSync();
  try {
    final letti = apri.readIntoSync(testa);
    if (letti < 16) return StatoFile.cifrato;
  } finally {
    apri.closeSync();
  }
  return String.fromCharCodes(testa) == 'SQLite format 3\u0000' ? StatoFile.inChiaro : StatoFile.cifrato;
}

/// File che accompagnano il database (registro WAL e memoria condivisa).
List<File> fileDelDatabase(String percorso) => [
  File(percorso),
  File('$percorso-wal'),
  File('$percorso-shm'),
  File('$percorso-journal'),
];

/// Le opzioni con cui PowerSync apre il database cifrato.
EncryptionOptions opzioniCifratura(String chiave) => EncryptionOptions(key: chiave);

/// Cifra sul posto un database in chiaro, con lo stesso schema che usa
/// PowerSync ([EncryptionOptions] con compatibilita' SQLCipher).
///
/// Prima si svuota il registro WAL nel file principale e si passa al giornale
/// classico: SQLite3MultipleCiphers non cambia la chiave di un database in WAL.
/// PowerSync rimette il WAL alla prossima apertura.
void cifraSulPosto(String percorso, String chiave) {
  final db = sql.sqlite3.open(percorso);
  try {
    db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    db.execute('PRAGMA journal_mode = DELETE');
    for (final p in opzioniCifratura(chiave).pragmaStatements()) {
      // la chiave non va messa con "key" (aprirebbe come cifrato): si usa "rekey"
      if (p.startsWith('PRAGMA key')) {
        db.execute(p.replaceFirst('PRAGMA key', 'PRAGMA rekey'));
      } else {
        db.execute(p);
      }
    }
  } finally {
    db.close();
  }
  if (statoFile(percorso) != StatoFile.cifrato) {
    throw StateError('Il database non risulta cifrato dopo la conversione');
  }
}

/// Prepara la cifratura del database in [percorso] e restituisce le opzioni
/// da passare a `PowerSyncDatabase(encryption: ...)`.
///
/// - nessuna chiave salvata: se ne crea una nuova e la si salva;
/// - database in chiaro: lo si cifra sul posto;
/// - database cifrato ma chiave persa (portachiavi azzerato, ripristino del
///   sistema): il file non si puo' piu' aprire; si toglie e i dati tornano dal
///   server alla prossima sincronizzazione.
///
/// Se il portachiavi non funziona e il database non e' ancora cifrato, l'app
/// continua in chiaro (e lo scrive nel registro) invece di non partire.
Future<EncryptionOptions?> preparaCifratura(String percorso, CustodeChiave custode) async {
  final stato = statoFile(percorso);
  String? chiave;
  try {
    chiave = await _leggiConRiprova(custode);
  } catch (e, pila) {
    if (stato != StatoFile.cifrato) {
      Registro.errore('Portachiavi non disponibile: database lasciato in chiaro', e, pila);
      return null;
    }
    // la chiave c'era ma il sistema non la restituisce piu' (es. ripristino
    // del telefono): il file e' perso, come se la chiave mancasse
    Registro.errore('Chiave del database illeggibile', e, pila);
    chiave = null;
  }

  if (chiave == null || chiave.isEmpty) {
    if (stato == StatoFile.cifrato) {
      Registro.avviso('Chiave del database persa: il database locale viene ricreato dal server');
      for (final f in fileDelDatabase(percorso)) {
        if (f.existsSync()) f.deleteSync();
      }
    }
    chiave = nuovaChiave();
    try {
      await custode.scrivi(chiave);
      // riletta: se il portachiavi non la conserva, meglio restare in chiaro
      if (await custode.leggi() != chiave) throw StateError('chiave non conservata');
    } catch (e, pila) {
      Registro.errore('Portachiavi non disponibile: database lasciato in chiaro', e, pila);
      return null;
    }
  }

  if (statoFile(percorso) == StatoFile.inChiaro) {
    cifraSulPosto(percorso, chiave);
    Registro.avviso('Database locale cifrato (era in chiaro)');
  }
  return opzioniCifratura(chiave);
}

Future<String?> _leggiConRiprova(CustodeChiave custode) async {
  try {
    return await custode.leggi();
  } catch (_) {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return custode.leggi();
  }
}

/// Per il lavoro in sfondo (Android, app chiusa): solo lettura della chiave,
/// mai creazione o conversione, cosi' non si accavalla con l'app che parte
/// nello stesso momento. Restituisce `null` se il lavoro va saltato (database
/// ancora da preparare dall'app), altrimenti le opzioni con cui aprirlo
/// (`cifratura` nulla = database in chiaro).
Future<({EncryptionOptions? cifratura})?> cifraturaPerSfondo(String percorso, CustodeChiave custode) async {
  switch (statoFile(percorso)) {
    case StatoFile.assente:
      return null;
    case StatoFile.inChiaro:
      return (cifratura: null);
    case StatoFile.cifrato:
      final String? chiave;
      try {
        chiave = await custode.leggi();
      } catch (e) {
        Registro.avviso('Lavoro in sfondo: chiave del database non leggibile', e);
        return null;
      }
      if (chiave == null || chiave.isEmpty) return null;
      return (cifratura: opzioniCifratura(chiave));
  }
}
