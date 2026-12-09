import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';
import 'package:powersync/powersync.dart' show PowerSyncDatabase;
import 'package:uuid/uuid.dart';

import 'promemoria.dart';

const _uuid = Uuid();

/// Scelta dell'editor per una spesa (o entrata) prevista una volta sola.
const unaVoltaSola = 'Una volta sola';

/// Frequenze proposte nell'editor.
const frequenzeComuni = <String, Frequenza>{
  'Settimanale': Frequenza.settimanale,
  'Mensile': Frequenza.mensile,
  'Bimestrale': Frequenza.bimestrale,
  'Trimestrale': Frequenza.trimestrale,
  'Semestrale': Frequenza.semestrale,
  'Annuale': Frequenza.annuale,
  'Ogni 2 anni': Frequenza.biennale,
};

class Scadenza {
  Scadenza({
    required this.id,
    required this.spaceId,
    required this.tipo,
    required this.nome,
    required this.importoCent,
    required this.importoStimato,
    required this.frequenza,
    required this.inizio,
    required this.stato,
    this.fine,
    this.creata,
    this.accountId,
    this.conto,
    this.categoryId,
    this.chiaveCategoria,
    this.testo,
    this.note,
    this.numeroPagamenti = 0,
    this.pagamenti = const [],
    this.importiPagati = const [],
    this.giorniPreavviso = preavvisoPredefinito,
  });

  final String id;
  final String spaceId;
  final String tipo;
  final String nome;
  final int importoCent;
  final bool importoStimato;
  final Frequenza frequenza;
  final DateTime inizio;
  final DateTime? fine;

  /// Quando e' stata inserita.
  final DateTime? creata;
  final String? accountId;
  final String? conto;
  final String? categoryId;

  /// Chiave della categoria di sistema (o di quella da cui discende una
  /// categoria personale): serve a trovare il settore.
  final String? chiaveCategoria;

  /// Testo con cui riconoscere i pagamenti nei movimenti.
  final String? testo;
  final String? note;
  final StatoScadenza stato;
  final int numeroPagamenti;

  /// Date dei pagamenti collegati.
  final List<DateTime> pagamenti;

  /// Pagamenti collegati con il loro importo (con segno), dal piu' vecchio.
  final List<(DateTime, int)> importiPagati;

  /// Giorni prima della scadenza in cui arriva il promemoria (vuoto = nessuno).
  final List<int> giorniPreavviso;

  bool get entrata => importoCent > 0;

  /// Spesa (o entrata) prevista una volta sola: vacanza, regali, tagliando.
  bool get unaTantum => eUnaTantum(inizio, fine);

  /// Peso sul mese; 0 per quelle una tantum, che non sono spese fisse.
  int get mensileCent => unaTantum ? 0 : mensileEquivalenteCent(importoCent, frequenza);
  String get descrizioneFrequenza => unaTantum
      ? 'Una volta sola: ${inizio.day} ${nomeMese(inizio.month)} ${inizio.year}'
      : descriviFrequenza(frequenza, inizio);
  Settore get settore => settorePer(chiaveCategoria: chiaveCategoria, tipo: tipo, entrata: entrata);

  /// La scadenza per la previsione: con l'importo stimato le bollette pesano
  /// come lo stesso periodo dell'anno prima o come gli ultimi pagamenti.
  ScadenzaPrevista get prevista => ScadenzaPrevista(
    id: id,
    nome: nome,
    importoCent: importoCent,
    frequenza: frequenza,
    inizio: inizio,
    fine: fine,
    pagamenti: pagamenti,
    stimato: importoStimato,
    importiPagati: importiPagati,
  );
}

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Abbonamenti, bollette, affitto, bollo e le altre spese (o entrate) fisse.
class ArchivioScadenze {
  ArchivioScadenze(this.db, {required this.utenteId, DateTime Function()? oggi})
    : oggi = oggi ?? DateTime.now;

  final PowerSyncDatabase db;
  final String? Function() utenteId;
  final DateTime Function() oggi;

  static const _sql = '''
    SELECT r.*, a.nome AS conto, COALESCE(c.chiave, p.chiave, n.chiave) AS chiave_categoria,
           (SELECT group_concat(t.data) FROM transactions t
             WHERE t.recurrence_id = r.id AND t.deleted_at IS NULL) AS pagamenti,
           (SELECT group_concat(x) FROM (SELECT t.data || '=' || t.importo_cent AS x FROM transactions t
             WHERE t.recurrence_id = r.id AND t.deleted_at IS NULL ORDER BY t.data)) AS importi_pagati
    FROM recurrences r
    LEFT JOIN accounts a ON a.id = r.account_id
    LEFT JOIN categories c ON c.id = r.category_id
    LEFT JOIN categories p ON p.id = c.parent_id
    LEFT JOIN categories n ON n.id = p.parent_id
    WHERE r.deleted_at IS NULL AND COALESCE(r.attiva, 1) = 1
  ''';

  Scadenza? _leggi(Map<String, Object?> x) {
    final Frequenza frequenza;
    try {
      frequenza = Frequenza.daRrule(x['rrule'] as String? ?? '');
    } on FormatException {
      return null;
    }
    final inizio = DateTime.tryParse(x['data_inizio'] as String? ?? '');
    if (inizio == null) return null;
    final fine = DateTime.tryParse(x['data_fine'] as String? ?? '');
    final pagamenti = [for (final p in ((x['pagamenti'] as String?) ?? '').split(',')) ?DateTime.tryParse(p)];
    return Scadenza(
      id: x['id'] as String,
      spaceId: x['space_id'] as String,
      tipo: x['tipo'] as String? ?? 'altro',
      nome: x['nome'] as String? ?? '',
      importoCent: x['importo_cent'] as int? ?? 0,
      importoStimato: (x['importo_stimato'] as int? ?? 0) == 1,
      frequenza: frequenza,
      inizio: inizio,
      fine: fine,
      creata: DateTime.tryParse(x['created_at'] as String? ?? '')?.toLocal(),
      accountId: x['account_id'] as String?,
      conto: x['conto'] as String?,
      categoryId: x['category_id'] as String?,
      chiaveCategoria: x['chiave_categoria'] as String?,
      testo: x['fornitore'] as String?,
      note: x['note'] as String?,
      numeroPagamenti: pagamenti.length,
      pagamenti: pagamenti,
      importiPagati: [
        for (final p in ((x['importi_pagati'] as String?) ?? '').split(','))
          if (p.split('=') case [final d, final v])
            if ((DateTime.tryParse(d), int.tryParse(v)) case (final DateTime g, final int c)) (g, c),
      ],
      giorniPreavviso: leggiPreavviso(x['giorni_preavviso'] as String?),
      stato: statoScadenza(
        frequenza: frequenza,
        inizio: inizio,
        fine: fine,
        pagamenti: pagamenti,
        oggi: oggi(),
      ),
    );
  }

  /// Scadenze attive, lette una volta.
  Future<List<Scadenza>> elenco() async => [for (final x in await db.getAll(_sql)) ?_leggi(x)];

  /// Scadenze attive ordinate per prossima data.
  Stream<List<Scadenza>> scadenze() => db
      .watch(_sql, triggerOnTables: const {'recurrences', 'transactions', 'accounts', 'categories'})
      .map((r) {
        final elenco = [for (final x in r) ?_leggi(x)];
        elenco.sort((a, b) {
          final pa = a.stato.prossima, pb = b.stato.prossima;
          if (pa == null || pb == null) return pa == null ? (pb == null ? 0 : 1) : -1;
          return pa.compareTo(pb);
        });
        return elenco;
      });

  /// Salva (crea o modifica) una scadenza e le collega i pagamenti gia' presenti.
  /// Restituisce l'id e quanti movimenti sono stati collegati.
  Future<(String, int)> salva({
    String? id,
    required String spaceId,
    required String tipo,
    required String nome,
    required int importoCent,
    required bool importoStimato,
    required Frequenza frequenza,
    required DateTime inizio,
    DateTime? fine,
    String? accountId,
    String? categoryId,
    String? testo,
    String? note,
    List<int>? giorniPreavviso,
    Iterable<String> movimentiDaCollegare = const [],
  }) async {
    final valori = <String, Object?>{
      'space_id': spaceId,
      'tipo': tipo,
      'nome': nome.trim(),
      'account_id': accountId,
      'category_id': categoryId,
      'importo_cent': importoCent,
      'importo_stimato': importoStimato ? 1 : 0,
      'rrule': frequenza.toRrule(),
      'data_inizio': _data(inizio),
      'data_fine': fine == null ? null : _data(fine),
      'fornitore': testo == null || normalizzaTesto(testo).isEmpty ? null : testo.trim(),
      'note': note == null || note.trim().isEmpty ? null : note.trim(),
      if (giorniPreavviso != null)
        'giorni_preavviso': jsonEncode(({...giorniPreavviso}.toList()..sort()).reversed.toList()),
    };
    final nuovoId = id ?? _uuid.v4();
    var collegati = 0;
    await db.writeTransaction((tx) async {
      if (id == null) {
        valori['id'] = nuovoId;
        valori['attiva'] = 1;
        valori['created_by'] = utenteId();
        valori['created_at'] = DateTime.now().toUtc().toIso8601String();
        final colonne = valori.keys.toList();
        await tx.execute(
          'INSERT INTO recurrences (${colonne.join(', ')}) VALUES (${List.filled(colonne.length, '?').join(', ')})',
          [for (final c in colonne) valori[c]],
        );
      } else {
        final colonne = valori.keys.toList();
        await tx.execute('UPDATE recurrences SET ${colonne.map((c) => '$c = ?').join(', ')} WHERE id = ?', [
          for (final c in colonne) valori[c],
          id,
        ]);
      }

      final daCollegare = {...movimentiDaCollegare};
      final t = valori['fornitore'] as String?;
      if (t != null) {
        // pagamenti gia' importati negli ultimi 13 mesi: stesso spazio, non ancora collegati
        final adesso = oggi();
        final dal = DateTime(adesso.year - 1, adesso.month - 1, adesso.day);
        final candidati = await tx.getAll(
          '''
          SELECT id, descrizione, note, importo_cent, tipo FROM transactions
          WHERE space_id = ? AND deleted_at IS NULL AND recurrence_id IS NULL AND data >= ?
        ''',
          [spaceId, _data(dal)],
        );
        for (final c in candidati) {
          if (eUnPagamento(
            testoScadenza: t,
            importoScadenzaCent: importoCent,
            descrizione: c['descrizione'] as String? ?? '',
            note: c['note'] as String?,
            importoCent: c['importo_cent'] as int,
            tipo: c['tipo'] as String,
          )) {
            daCollegare.add(c['id'] as String);
          }
        }
      }
      for (final m in daCollegare) {
        await tx.execute(
          'UPDATE transactions SET recurrence_id = ? WHERE id = ? AND recurrence_id IS NOT ?',
          [nuovoId, m, nuovoId],
        );
      }
      collegati = daCollegare.length;
    });
    return (nuovoId, collegati);
  }

  /// Toglie la scadenza (i movimenti restano, senza collegamento).
  Future<void> elimina(String id) => db.writeTransaction((tx) async {
    await tx.execute("UPDATE recurrences SET deleted_at = ?, attiva = 0 WHERE id = ?", [
      DateTime.now().toUtc().toIso8601String(),
      id,
    ]);
    await tx.execute('UPDATE transactions SET recurrence_id = NULL WHERE recurrence_id = ?', [id]);
  });

  /// Disattiva una scadenza (es. abbonamento disdetto): sparisce da scadenze,
  /// previsioni e promemoria; i pagamenti collegati restano.
  Future<void> disattiva(String id) => db.execute(
    'UPDATE recurrences SET attiva = 0, updated_at = ? WHERE id = ?',
    [DateTime.now().toUtc().toIso8601String(), id],
  );

  /// Pagamenti ricorrenti trovati negli ultimi 13 mesi e non ancora salvati come scadenze.
  Future<List<RicorrenzaProposta>> proposte() async {
    final adesso = oggi();
    final dal = DateTime(adesso.year - 1, adesso.month - 1, adesso.day);
    final righe = await db.getAll(
      '''
      SELECT t.id, t.data, t.importo_cent, t.tipo, COALESCE(t.descrizione, '') AS descrizione,
             t.account_id, t.space_id, t.recurrence_id, MIN(s.category_id) AS category_id
      FROM transactions t
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ?
      GROUP BY t.id
    ''',
      [_data(dal)],
    );
    final esistenti = await db.getAll('SELECT fornitore, nome FROM recurrences WHERE deleted_at IS NULL');
    final coperti = {
      for (final e in esistenti) ...[
        if (e['fornitore'] case final String f) normalizzaTesto(f),
        if (e['nome'] case final String n) normalizzaTesto(n),
      ],
    };
    final daSmistare = {
      idCategoria(CategoriePredefinite.daCategorizzare),
      idCategoria(CategoriePredefinite.entrataVaria),
    };
    return rilevaRicorrenze(
      [
        for (final x in righe)
          MovimentoStorico(
            id: x['id'] as String,
            data: DateTime.parse(x['data'] as String),
            importoCent: x['importo_cent'] as int,
            tipo: x['tipo'] as String,
            descrizione: x['descrizione'] as String,
            accountId: x['account_id'] as String,
            spaceId: x['space_id'] as String,
            recurrenceId: x['recurrence_id'] as String?,
            categoryId: daSmistare.contains(x['category_id']) ? null : x['category_id'] as String?,
          ),
      ],
      oggi: adesso,
      testiGiaCoperti: coperti,
    );
  }

  /// Collega i movimenti di un import alle scadenze dello stesso spazio
  /// (modifica le righe del piano prima che vengano scritte).
  Future<int> collegaImport(PianoImport piano) async {
    final righe = await db.getAll(
      "SELECT id, space_id, fornitore, importo_cent FROM recurrences "
      "WHERE deleted_at IS NULL AND COALESCE(attiva, 1) = 1 AND fornitore IS NOT NULL",
    );
    if (righe.isEmpty) return 0;
    var collegati = 0;
    for (final m in piano.movimenti) {
      final v = m.valori;
      for (final r in righe) {
        if (r['space_id'] != v['space_id']) continue;
        if (eUnPagamento(
          testoScadenza: r['fornitore'] as String,
          importoScadenzaCent: r['importo_cent'] as int,
          descrizione: v['descrizione'] as String? ?? '',
          note: v['note'] as String?,
          importoCent: v['importo_cent'] as int,
          tipo: v['tipo'] as String,
        )) {
          v['recurrence_id'] = r['id'];
          collegati++;
          break;
        }
      }
    }
    return collegati;
  }
}
