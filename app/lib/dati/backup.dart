import 'dart:typed_data';

import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';
import 'resoconto.dart';
import 'schema.dart';
import 'scontrini.dart';

const _uuid = Uuid();

/// Il file di backup creato.
class FileBackup {
  FileBackup({
    required this.byte,
    required this.movimenti,
    required this.scontrini,
    required this.scontriniMancanti,
  });
  final Uint8List byte;
  final int movimenti;
  final int scontrini;

  /// Scontrini che non erano su questo dispositivo e non si sono potuti scaricare.
  final int scontriniMancanti;
}

class EsitoRipristino {
  EsitoRipristino({
    required this.creatoIl,
    required this.righe,
    required this.movimenti,
    required this.giaPresenti,
    required this.scartate,
    required this.spaziCreati,
    required this.scontrini,
  });

  /// Quando era stato fatto il backup.
  final DateTime creatoIl;
  final int righe;
  final int movimenti;
  final int giaPresenti;
  final int scartate;
  final int spaziCreati;
  final int scontrini;
}

/// Backup completo (zip con dati.json, movimenti.xlsx e foto degli scontrini) e ripristino.
class ArchivioBackup {
  ArchivioBackup(this.archivio, {this.scontrini});

  final Archivio archivio;
  final ArchivioScontrini? scontrini;

  /// Tutte le righe sincronizzate degli spazi, comprese quelle eliminate.
  /// Le categorie di sistema restano fuori: sono uguali per tutti.
  Future<Backup> dati({DateTime? adesso}) async {
    final tabelle = <String, List<Map<String, Object?>>>{};
    for (final t in schema.tables) {
      if (t.localOnly) continue;
      final filtro = t.name == 'categories' ? ' WHERE space_id IS NOT NULL' : '';
      tabelle[t.name] = [
        for (final r in await archivio.db.getAll('SELECT * FROM ${t.name}$filtro')) Map.of(r),
      ];
    }
    return Backup(creatoIl: adesso ?? DateTime.now(), utenteId: archivio.utenteId(), tabelle: tabelle);
  }

  Future<FileBackup> crea({DateTime? adesso, List<int> Function(List<int>)? comprimi}) async {
    final oggi = adesso ?? DateTime.now();
    final backup = await dati(adesso: oggi);
    final file = <String, List<int>>{nomeDatiBackup: backup.comeByte()};

    final estremi = await archivio.db.get(
      "SELECT MIN(data) AS primo, MAX(data) AS ultimo FROM transactions WHERE deleted_at IS NULL AND stato = 'registrato'",
    );
    if (estremi['primo'] case final String primo) {
      final ultimo = DateTime.parse(estremi['ultimo'] as String);
      final resoconto = await archivio.resoconto(
        da: DateTime.parse(primo),
        a: ultimo.isAfter(oggi) ? ultimo : oggi,
      );
      file['movimenti.xlsx'] = creaResocontoXlsx(resoconto, comprimi: comprimi);
    }

    var inclusi = 0, mancanti = 0;
    if (scontrini case final archivioScontrini?) {
      for (final r in backup.righe('attachments')) {
        if (r['deleted_at'] != null) continue;
        final s = Scontrino(
          id: r['id'] as String,
          spaceId: r['space_id'] as String,
          transactionId: r['transaction_id'] as String,
          percorso: r['percorso'] as String,
          mime: r['mime'] as String?,
        );
        final f = await archivioScontrini.file(s);
        if (f == null) {
          mancanti++;
          continue;
        }
        file['$cartellaScontriniBackup${s.percorso}'] = await f.readAsBytes();
        inclusi++;
      }
    }
    return FileBackup(
      byte: creaZip(file, comprimi: comprimi),
      movimenti: backup.movimenti,
      scontrini: inclusi,
      scontriniMancanti: mancanti,
    );
  }

  /// Legge il backup senza ripristinarlo (per chiedere conferma).
  Backup leggi(Uint8List zip, {List<int> Function(List<int>)? decomprimi}) {
    final file = leggiZip(zip, decomprimi: decomprimi);
    final dati = file[nomeDatiBackup];
    if (dati == null) throw const FormatException('Il file non è un backup di Gestione Fondi.');
    return Backup.daByte(dati);
  }

  /// Rimette i dati del backup che mancano; quelli gia' presenti restano come sono.
  Future<EsitoRipristino> ripristina(Uint8List zip, {List<int> Function(List<int>)? decomprimi}) async {
    final file = leggiZip(zip, decomprimi: decomprimi);
    final dati = file[nomeDatiBackup];
    if (dati == null) throw const FormatException('Il file non è un backup di Gestione Fondi.');
    final backup = Backup.daByte(dati);
    final utente = archivio.utenteId();
    if (utente == null) throw StateError('Nessun utente collegato');
    final db = archivio.db;

    final spazi = [
      for (final r in await db.getAll('SELECT id, tipo, nome, owner_id FROM spaces WHERE deleted_at IS NULL'))
        SpazioPresente(
          id: r['id'] as String,
          tipo: r['tipo'] as String,
          nome: r['nome'] as String,
          ownerId: r['owner_id'] as String?,
        ),
    ];
    final locali = {for (final t in schema.tables) t.name};
    final idPresenti = <String, Set<String>>{
      for (final t in ordineRipristino)
        if (locali.contains(t)) t: {for (final r in await db.getAll('SELECT id FROM $t')) r['id'] as String},
    };
    final persone = {
      utente,
      for (final r in await db.getAll('SELECT user_id FROM space_members')) r['user_id'] as String,
    };
    final piano = pianificaRipristino(
      backup: backup,
      utenteId: utente,
      spazi: spazi,
      idPresenti: idPresenti,
      persone: persone,
      nuovoId: _uuid.v4,
    );

    final colonne = {
      for (final t in schema.tables) t.name: {'id', for (final c in t.columns) c.name},
    };
    var scritte = 0;
    await db.writeTransaction((tx) async {
      for (final e in piano.spaziDaCreare.entries) {
        await tx.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, ?, 'condiviso', ?)", [
          e.key,
          e.value,
          utente,
        ]);
      }
      for (final (tabella, riga) in piano.righe) {
        final ammesse = colonne[tabella];
        if (ammesse == null) continue;
        final valori = {
          for (final c in riga.entries)
            if (ammesse.contains(c.key) && c.value != null) c.key: c.value,
        };
        final nomi = valori.keys.toList();
        await tx.execute(
          'INSERT INTO $tabella (${nomi.join(', ')}) VALUES (${List.filled(nomi.length, '?').join(', ')})',
          [for (final n in nomi) valori[n]],
        );
        scritte++;
      }
    });

    var foto = 0;
    if (scontrini case final archivioScontrini?) {
      final ripristinati = {
        for (final (t, r) in piano.righe)
          if (t == 'attachments') r['percorso'] as String: r,
      };
      for (final e in piano.percorsi.entries) {
        final byte = file['$cartellaScontriniBackup${e.key}'];
        final riga = ripristinati[e.value];
        if (byte == null || riga == null) continue;
        await archivioScontrini.ripristinaFile(
          id: riga['id'] as String,
          percorso: e.value,
          byte: byte,
          mime: riga['mime'] as String?,
        );
        foto++;
      }
      if (foto > 0) await archivioScontrini.invia();
    }
    return EsitoRipristino(
      creatoIl: backup.creatoIl,
      righe: scritte,
      movimenti: piano.contaDi('transactions'),
      giaPresenti: piano.giaPresenti,
      scartate: piano.scartate,
      spaziCreati: piano.spaziDaCreare.length,
      scontrini: foto,
    );
  }
}
