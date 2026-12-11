import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'registro.dart';

const _uuid = Uuid();

/// Limite di un file, uguale a quello del bucket "scontrini" su Supabase.
const maxByteScontrino = 10 * 1024 * 1024;

/// Formati accettati.
const mimeScontrino = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'pdf': 'application/pdf',
};

/// Foto o PDF di uno scontrino allegato a un movimento.
class Scontrino {
  const Scontrino({
    required this.id,
    required this.spaceId,
    required this.transactionId,
    required this.percorso,
    this.mime,
    this.byte,
    this.daInviare = false,
  });

  final String id;
  final String spaceId;
  final String transactionId;

  /// Percorso nel bucket: `{space_id}/{transaction_id}/{id}.jpg`.
  final String percorso;
  final String? mime;
  final int? byte;

  /// Il file e' solo su questo dispositivo: non e' ancora arrivato al server.
  final bool daInviare;

  bool get pdf => mime == 'application/pdf' || percorso.toLowerCase().endsWith('.pdf');
}

/// I file degli scontrini sul server.
abstract interface class ArchivioFileRemoto {
  Future<void> carica(String percorso, Uint8List byte, String mime);
  Future<Uint8List> scarica(String percorso);
  Future<void> elimina(String percorso);
}

/// Bucket privato "scontrini" di Supabase Storage: ogni file sta nella cartella
/// del suo spazio e lo vedono solo i membri dello spazio.
class StorageSupabase implements ArchivioFileRemoto {
  StorageSupabase(this.client, {this.bucket = 'scontrini'});
  final SupabaseClient client;
  final String bucket;

  @override
  Future<void> carica(String percorso, Uint8List byte, String mime) => client.storage
      .from(bucket)
      .uploadBinary(percorso, byte, fileOptions: FileOptions(contentType: mime, upsert: true));

  @override
  Future<Uint8List> scarica(String percorso) => client.storage.from(bucket).download(percorso);

  @override
  Future<void> elimina(String percorso) => client.storage.from(bucket).remove([percorso]);
}

/// Scontrini dei movimenti: il file resta anche sul dispositivo, cosi' si vede
/// senza rete; l'invio al server avviene appena possibile, in ordine.
class ArchivioScontrini {
  ArchivioScontrini(this.db, {required this.cartella, this.remoto});

  final PowerSyncDatabase db;

  /// Cartella locale dei file.
  final Directory cartella;
  final ArchivioFileRemoto? remoto;

  /// Ultimo errore di invio (null se l'ultimo invio e' andato bene).
  final errore = ValueNotifier<String?>(null);
  Future<void>? _invio;
  StreamSubscription<SyncStatus>? _rete;
  bool _eraCollegato = false;

  /// Appena la sincronizzazione torna collegata, riprova a inviare la coda:
  /// senza, un invio fallito aspettava la prossima apertura dell'app.
  void riprovaQuandoTornaLaRete(Stream<SyncStatus> stati) {
    _rete ??= stati.listen((s) {
      if (s.connected && !_eraCollegato) unawaited(invia());
      _eraCollegato = s.connected;
    });
  }

  Future<void> chiudi() async {
    await _rete?.cancel();
    _rete = null;
  }

  Stream<List<Scontrino>> diMovimento(String transactionId) => db
      .watch(
        '''
        SELECT a.id, a.space_id, a.transaction_id, a.percorso, a.mime, a.dimensione_byte,
               EXISTS (SELECT 1 FROM scontrini_in_coda q WHERE q.id = a.id AND q.azione = 'carica') AS da_inviare
        FROM attachments a
        WHERE a.transaction_id = ? AND a.deleted_at IS NULL
        ORDER BY a.created_at, a.id
      ''',
        parameters: [transactionId],
      )
      .map(
        (r) => [
          for (final x in r)
            Scontrino(
              id: x['id'] as String,
              spaceId: x['space_id'] as String,
              transactionId: x['transaction_id'] as String,
              percorso: x['percorso'] as String,
              mime: x['mime'] as String?,
              byte: x['dimensione_byte'] as int?,
              daInviare: x['da_inviare'] == 1,
            ),
        ],
      );

  File _fileLocale(String percorso) => File(p.joinAll([cartella.path, ...percorso.split('/')]));

  /// Allega un file al movimento. [estensione] decide il formato (jpg, png, webp, pdf).
  Future<Scontrino> aggiungi({
    required String spaceId,
    required String transactionId,
    required Uint8List byte,
    required String estensione,
  }) async {
    var ext = estensione.toLowerCase().replaceFirst('.', '');
    final mime = mimeScontrino[ext];
    if (mime == null) throw ArgumentError('Formato non supportato: usa una foto (JPG, PNG, WebP) o un PDF.');
    if (byte.length > maxByteScontrino) throw ArgumentError('Il file supera i 10 MB.');
    if (ext == 'jpeg') ext = 'jpg';
    final id = _uuid.v4();
    final percorso = '$spaceId/$transactionId/$id.$ext';
    final file = _fileLocale(percorso);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(byte, flush: true);
    await db.writeTransaction((tx) async {
      await tx.execute(
        'INSERT INTO attachments (id, space_id, transaction_id, percorso, mime, dimensione_byte, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [id, spaceId, transactionId, percorso, mime, byte.length, DateTime.now().toUtc().toIso8601String()],
      );
      await tx.execute(
        "INSERT INTO scontrini_in_coda (id, azione, percorso, mime) VALUES (?, 'carica', ?, ?)",
        [id, percorso, mime],
      );
    });
    unawaited(invia());
    return Scontrino(
      id: id,
      spaceId: spaceId,
      transactionId: transactionId,
      percorso: percorso,
      mime: mime,
      byte: byte.length,
      daInviare: true,
    );
  }

  /// Rimette sul dispositivo il file di uno scontrino ripristinato da un backup
  /// e lo mette in coda per il server.
  Future<void> ripristinaFile({
    required String id,
    required String percorso,
    required Uint8List byte,
    String? mime,
  }) async {
    final file = _fileLocale(percorso);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(byte, flush: true);
    await db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM scontrini_in_coda WHERE id = ?', [id]);
      await tx.execute(
        "INSERT INTO scontrini_in_coda (id, azione, percorso, mime) VALUES (?, 'carica', ?, ?)",
        [
          id,
          percorso,
          mime ?? mimeScontrino[p.extension(percorso).replaceFirst('.', '').toLowerCase()] ?? 'image/jpeg',
        ],
      );
    });
  }

  /// Il file sul dispositivo; se manca (scontrino aggiunto da un altro
  /// dispositivo) lo scarica. Null se non e' raggiungibile ora.
  Future<File?> file(Scontrino s) async {
    final f = _fileLocale(s.percorso);
    if (await f.exists()) return f;
    final r = remoto;
    if (r == null) return null;
    try {
      final byte = await r.scarica(s.percorso);
      await f.parent.create(recursive: true);
      await f.writeAsBytes(byte, flush: true);
      return f;
    } catch (e) {
      Registro.avviso('Scontrino non scaricato (${s.percorso})', e);
      return null;
    }
  }

  /// Toglie lo scontrino dal movimento e cancella il file, qui e sul server.
  Future<void> elimina(Scontrino s) async {
    await db.writeTransaction((tx) async {
      await tx.execute('UPDATE attachments SET deleted_at = ? WHERE id = ?', [
        DateTime.now().toUtc().toIso8601String(),
        s.id,
      ]);
      await tx.execute('DELETE FROM scontrini_in_coda WHERE id = ?', [s.id]);
      await tx.execute("INSERT INTO scontrini_in_coda (id, azione, percorso) VALUES (?, 'elimina', ?)", [
        s.id,
        s.percorso,
      ]);
    });
    final f = _fileLocale(s.percorso);
    try {
      if (await f.exists()) await f.delete();
    } on FileSystemException catch (e) {
      Registro.avviso('File locale non cancellato', e);
    }
    unawaited(invia());
  }

  /// File ancora da inviare al server.
  Stream<int> inCoda() => db
      .watch("SELECT COUNT(*) AS n FROM scontrini_in_coda WHERE azione = 'carica'")
      .map((r) => r.first['n'] as int);

  /// Invia al server i file in coda, uno alla volta. Al primo errore si ferma:
  /// riprova alla prossima apertura dell'app o al prossimo scontrino.
  Future<void> invia() => _invio ??= _invia().whenComplete(() => _invio = null);

  Future<void> _invia() async {
    final r = remoto;
    if (r == null) return;
    while (true) {
      final coda = await db.getAll('SELECT id, azione, percorso, mime FROM scontrini_in_coda');
      if (coda.isEmpty) {
        errore.value = null;
        return;
      }
      for (final x in coda) {
        final percorso = x['percorso'] as String;
        try {
          if (x['azione'] == 'carica') {
            final f = _fileLocale(percorso);
            if (await f.exists()) {
              await r.carica(percorso, await f.readAsBytes(), (x['mime'] as String?) ?? 'image/jpeg');
            }
          } else {
            await r.elimina(percorso);
          }
        } catch (e) {
          errore.value = '$e';
          Registro.errore('Scontrino non inviato ($percorso)', e);
          return;
        }
        await db.execute('DELETE FROM scontrini_in_coda WHERE id = ? AND azione = ?', [x['id'], x['azione']]);
      }
    }
  }
}
