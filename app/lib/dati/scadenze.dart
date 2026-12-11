import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';
import 'package:powersync/powersync.dart' show PowerSyncDatabase;
import 'package:uuid/uuid.dart';

import 'archivio.dart' show leftJoinSplits;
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

  /// La scadenza e' una tredicesima o una quattordicesima.
  MensilitaExtra? get mensilita => mensilitaDi(this);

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

/// Una mensilita' da proporre per uno stipendio, pronta per l'editor.
typedef ProposteMensilita = ({String stipendioId, PropostaMensilita mensilita, RicorrenzaProposta proposta});

/// Tredicesima o quattordicesima, dalla categoria o dal nome.
MensilitaExtra? mensilitaDi(Scadenza s) {
  final m = mensilitaDaCategoria(s.chiaveCategoria);
  if (m != null) return m;
  final n = normalizzaTesto(s.nome);
  for (final x in MensilitaExtra.values) {
    if (n.contains(x.name)) return x;
  }
  return null;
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
    final chiaveCategoria = x['chiave_categoria'] as String?;
    var importo = x['importo_cent'] as int? ?? 0;
    // con una categoria di entrata (stipendio, tredicesima) e' un'entrata anche se
    // fu salvata col segno delle spese
    if (importo < 0 && (chiaveCategoria?.startsWith('entrata.') ?? false)) importo = -importo;
    return Scadenza(
      id: x['id'] as String,
      spaceId: x['space_id'] as String,
      tipo: x['tipo'] as String? ?? 'altro',
      nome: x['nome'] as String? ?? '',
      importoCent: importo,
      importoStimato: (x['importo_stimato'] as int? ?? 0) == 1,
      frequenza: frequenza,
      inizio: inizio,
      fine: fine,
      creata: DateTime.tryParse(x['created_at'] as String? ?? '')?.toLocal(),
      accountId: x['account_id'] as String?,
      conto: x['conto'] as String?,
      categoryId: x['category_id'] as String?,
      chiaveCategoria: chiaveCategoria,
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
  Future<List<Scadenza>> elenco() async =>
      _unisciMensilita([for (final x in await db.getAll(_sql)) ?_leggi(x)]);

  /// Copia di [s] con altri pagamenti e lo stato ricalcolato.
  Scadenza _conPagamenti(Scadenza s, List<DateTime> pagamenti, List<(DateTime, int)> importi) => Scadenza(
    id: s.id,
    spaceId: s.spaceId,
    tipo: s.tipo,
    nome: s.nome,
    importoCent: s.importoCent,
    importoStimato: s.importoStimato,
    frequenza: s.frequenza,
    inizio: s.inizio,
    fine: s.fine,
    creata: s.creata,
    accountId: s.accountId,
    conto: s.conto,
    categoryId: s.categoryId,
    chiaveCategoria: s.chiaveCategoria,
    testo: s.testo,
    note: s.note,
    numeroPagamenti: pagamenti.length,
    pagamenti: pagamenti,
    importiPagati: importi,
    giorniPreavviso: s.giorniPreavviso,
    stato: statoScadenza(
      frequenza: s.frequenza,
      inizio: s.inizio,
      fine: s.fine,
      pagamenti: pagamenti,
      oggi: oggi(),
    ),
  );

  /// Tredicesima e quattordicesima arrivate nello stesso bonifico dello
  /// stipendio: contano come pagate, e la parte in piu' non alza la stima
  /// dello stipendio.
  List<Scadenza> _unisciMensilita(List<Scadenza> elenco) {
    final extra = [
      for (final s in elenco)
        if (s.entrata && s.importoCent > 0 && mensilitaDi(s) != null) s,
    ];
    if (extra.isEmpty) return elenco;
    final adesso = oggi();
    final sostituite = <String, Scadenza>{};
    for (final m in extra) {
      for (final st in elenco) {
        if (st.spaceId != m.spaceId || !st.entrata || st.frequenza.unita != UnitaFrequenza.mese) continue;
        if (!eStipendio(chiaveCategoria: st.chiaveCategoria, nome: st.nome)) continue;
        final stipendio = sostituite[st.id] ?? st;
        final positivi = [
          for (final (_, v) in stipendio.importiPagati)
            if (v > 0) v,
        ]..sort();
        final abituale = positivi.length >= 3 ? positivi[positivi.length ~/ 2] : stipendio.importoCent;
        final mensilita = sostituite[m.id] ?? m;
        final attese = [
          for (final d in occorrenze(m.frequenza, m.inizio, dal: m.inizio, al: adesso, fine: m.fine))
            if (!mensilita.pagamenti.any((p) => giorniTra(d, p).abs() <= 25)) d,
        ];
        final trovate = mensilitaNeiBonifici(
          attese: attese,
          mensilitaCent: m.importoCent,
          stipendioCent: abituale,
          pagamentiStipendio: stipendio.importiPagati,
        );
        if (trovate.isEmpty) continue;
        sostituite[m.id] = _conPagamenti(mensilita, [
          ...mensilita.pagamenti,
          for (final (d, _) in trovate) d,
        ], [...mensilita.importiPagati, ...trovate]..sort((a, b) => a.$1.compareTo(b.$1)));
        final parti = {for (final (d, v) in trovate) d: v};
        sostituite[st.id] = _conPagamenti(stipendio, stipendio.pagamenti, [
          for (final (d, v) in stipendio.importiPagati) (d, v - (parti[d] ?? 0)),
        ]);
      }
    }
    return [for (final s in elenco) sostituite[s.id] ?? s];
  }

  /// Scadenze attive ordinate per prossima data.
  Stream<List<Scadenza>> scadenze() => db
      .watch(_sql, triggerOnTables: const {'recurrences', 'transactions', 'accounts', 'categories'})
      .map((r) {
        final elenco = _unisciMensilita([for (final x in r) ?_leggi(x)]);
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
            importoEsatto: tipo == 'rata',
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

  /// Movimenti degli ultimi 25 mesi come servono a riconoscere ricorrenze e rate:
  /// due anni abbondanti, cosi' anche bollo, polizze e gli altri pagamenti annuali
  /// hanno due pagamenti da confrontare (con 13 mesi ce n'era quasi sempre uno solo).
  Future<List<MovimentoStorico>> movimentiStorici() async {
    final adesso = oggi();
    final dal = DateTime(adesso.year - 2, adesso.month - 1, adesso.day);
    final righe = await db.getAll(
      '''
      SELECT t.id, t.data, t.importo_cent, t.tipo, COALESCE(t.descrizione, '') AS descrizione,
             t.account_id, t.space_id, t.recurrence_id, MIN(s.category_id) AS category_id
      FROM transactions t
      $leftJoinSplits
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ?
      GROUP BY t.id
    ''',
      [_data(dal)],
    );
    final daSmistare = {
      idCategoria(CategoriePredefinite.daCategorizzare),
      idCategoria(CategoriePredefinite.entrataVaria),
    };
    return [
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
    ];
  }

  /// Pagamenti ricorrenti trovati negli ultimi 25 mesi e non ancora salvati come scadenze.
  Future<List<RicorrenzaProposta>> proposte() async {
    final movimenti = await movimentiStorici();
    final esistenti = await db.getAll('SELECT fornitore, nome FROM recurrences WHERE deleted_at IS NULL');
    final coperti = {
      for (final e in esistenti) ...[
        if (e['fornitore'] case final String f) normalizzaTesto(f),
        if (e['nome'] case final String n) normalizzaTesto(n),
      ],
    };
    // Klarna, Scalapay e simili sono rate di un acquisto, non abbonamenti: li guarda ArchivioRate
    return rilevaRicorrenze(
      [
        for (final m in movimenti)
          if (fornitoreRate(m.descrizione) == null) m,
      ],
      oggi: oggi(),
      testiGiaCoperti: coperti,
    );
  }

  /// Cambia solo l'importo (con segno) di una scadenza: il prezzo e' cambiato.
  Future<void> aggiornaImporto(String id, int importoCent) => db.execute(
    'UPDATE recurrences SET importo_cent = ?, updated_at = ? WHERE id = ?',
    [importoCent, DateTime.now().toUtc().toIso8601String(), id],
  );

  static const _mensilitaScartate = 'mensilita_scartate';

  /// Tredicesima e quattordicesima da aggiungere alle entrate previste, per
  /// ogni stipendio (o pensione) che non le ha ancora.
  Future<List<ProposteMensilita>> proposteMensilita() async {
    final adesso = oggi();
    final scadenze = await elenco();
    final stipendi = [
      for (final s in scadenze)
        if (s.entrata &&
            s.frequenza.unita == UnitaFrequenza.mese &&
            eStipendio(chiaveCategoria: s.chiaveCategoria, nome: s.nome))
          s,
    ];
    if (stipendi.isEmpty) return const [];
    final scartate =
        ((await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [
                      _mensilitaScartate,
                    ]))?['valore']
                    as String? ??
                '')
            .split(',')
            .toSet();
    final dal = DateTime(adesso.year - 1, adesso.month - 1, adesso.day);
    final righe = await db.getAll(
      '''
      SELECT t.id, t.data, t.importo_cent, COALESCE(t.descrizione, '') AS descrizione, t.account_id,
             t.space_id, t.recurrence_id, MIN(c.chiave) AS chiave
      FROM transactions t
      $leftJoinSplits
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'entrata' AND t.data >= ?
      GROUP BY t.id
    ''',
      [_data(dal)],
    );
    final out = <ProposteMensilita>[];
    final fatti = <String>{};
    for (final st in stipendi) {
      // una proposta per spazio: due stipendi nello stesso spazio (coppia) hanno ognuno la sua
      final presenti = {
        for (final s in scadenze)
          if (s.spaceId == st.spaceId && s.accountId == st.accountId) ?mensilitaDi(s),
      };
      final entrate = [
        for (final x in righe)
          if (x['space_id'] == st.spaceId && x['account_id'] == st.accountId)
            MovimentoStorico(
              id: x['id'] as String,
              data: DateTime.parse(x['data'] as String),
              importoCent: x['importo_cent'] as int,
              tipo: 'entrata',
              descrizione: x['descrizione'] as String,
              accountId: x['account_id'] as String,
              spaceId: x['space_id'] as String,
              recurrenceId: x['recurrence_id'] as String?,
            ),
      ];
      final proposte = proponiMensilita(
        stipendioCent: st.importoCent,
        inizioStipendio: st.inizio,
        pagamentiStipendio: st.importiPagati,
        entrate: entrate,
        chiaviCategorie: {
          for (final x in righe)
            if (x['chiave'] case final String k) x['id'] as String: k,
        },
        oggi: adesso,
        giaPresenti: presenti,
      );
      for (final p in proposte) {
        final chiave = '${st.id}:${p.tipo.name}';
        if (scartate.contains(chiave) || !fatti.add(chiave)) continue;
        var prossima = p.data;
        while (prossima.isBefore(DateTime(adesso.year, adesso.month, adesso.day))) {
          prossima = DateTime(prossima.year + 1, prossima.month, prossima.day);
        }
        out.add((
          stipendioId: st.id,
          mensilita: p,
          proposta: RicorrenzaProposta(
            nome: p.tipo.nome,
            // mai il testo dello stipendio: i prossimi stipendi finirebbero sulla mensilita'
            testo: p.insiemeAlloStipendio ? '' : p.tipo.name,
            frequenza: Frequenza.annuale,
            importoCent: p.importoCent,
            importoVariabile: true,
            inizio: p.data,
            ultima: p.data,
            prossima: prossima,
            movimenti: p.movimenti,
            accountId: st.accountId ?? '',
            spaceId: st.spaceId,
          ),
        ));
      }
    }
    return out;
  }

  /// Non proporre piu' questa mensilita' per lo stipendio [stipendioId].
  Future<void> scartaMensilita(String stipendioId, MensilitaExtra tipo) => db.writeTransaction((tx) async {
    final r = await tx.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_mensilitaScartate]);
    final elenco = {...((r?['valore'] as String?) ?? '').split(',').where((x) => x.isNotEmpty)}
      ..add('$stipendioId:${tipo.name}');
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_mensilitaScartate]);
    await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
      _mensilitaScartate,
      elenco.join(','),
    ]);
  });

  /// Collega i movimenti di un import alle scadenze dello stesso spazio
  /// (modifica le righe del piano prima che vengano scritte).
  Future<int> collegaImport(PianoImport piano) async {
    final righe = await db.getAll(
      "SELECT id, space_id, tipo, fornitore, importo_cent FROM recurrences "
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
          importoEsatto: r['tipo'] == 'rata',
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
