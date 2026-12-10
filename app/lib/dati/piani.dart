import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';
import 'piano_risparmio.dart';
import 'scadenze.dart';
import 'viaggi.dart';

const _uuid = Uuid();

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _adesso() => DateTime.now().toUtc().toIso8601String();

class RigaBudget {
  RigaBudget({
    required this.id,
    required this.categoryId,
    required this.nome,
    required this.andamento,
    this.riporto = false,
    this.riportoCent = 0,
  });
  final String id;
  final String categoryId;

  /// L'avanzo (o lo sforamento) passa al mese dopo.
  final bool riporto;

  /// Avanzo accumulato dai mesi passati, gia' compreso nel limite di [andamento].
  final int riportoCent;

  /// Limite scelto, senza l'avanzo.
  int get limiteBaseCent => andamento.limiteCent - riportoCent;

  /// Percorso leggibile della categoria ("Alimentari › Spesa").
  final String nome;
  final AndamentoBudget andamento;
}

class BudgetMese {
  BudgetMese(this.mese, this.righe);
  final DateTime mese;
  final List<RigaBudget> righe;

  int get limiteCent => righe.fold(0, (t, r) => t + r.andamento.limiteCent);
  int get spesoCent => righe.fold(0, (t, r) => t + r.andamento.spesoCent);
}

/// Le entrate di un mese normale dello spazio e come sono gia' assegnate.
class AssegnazioneSpazio {
  const AssegnazioneSpazio(
    this.mese, {
    required this.fisse,
    required this.obiettiviCent,
    required this.viaggiCent,
    required this.riportoCent,
  });
  final AssegnazioneMese mese;

  /// Le scadenze contate tra le spese fisse (fuori dalle categorie con un limite).
  final List<Scadenza> fisse;
  final int obiettiviCent;
  final int viaggiCent;

  /// Avanzi (o sforamenti) dei mesi scorsi compresi nei limiti di questo mese.
  final int riportoCent;
}

class Obiettivo {
  Obiettivo({
    required this.id,
    required this.spaceId,
    required this.nome,
    required this.andamento,
    required this.perPersona,
    this.scadenza,
    this.accountId,
    this.conto,
    this.contoTipo,
  });
  final String id;
  final String spaceId;
  final String nome;
  final DateTime? scadenza;

  /// Conto collegato (es. il salvadanaio): il progresso segue il suo saldo.
  final String? accountId;
  final String? conto;

  /// Tipo del conto collegato (corrente, salvadanaio, risparmio...).
  final String? contoTipo;

  /// Il conto collegato e' uno di tutti i giorni: le spese lo fanno scendere
  /// e il progresso dell'obiettivo con lui.
  bool get segueContoSpendibile => contoTipo != null && contoSpendibile(contoTipo!);
  final AndamentoObiettivo andamento;

  /// Versamenti per persona (nome -> centesimi), se non collegato a un conto.
  final Map<String, int> perPersona;
}

/// Budget mensili per categoria e obiettivi di risparmio.
class ArchivioPiani {
  ArchivioPiani(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  /// Rilancia [calcola] a ogni modifica delle tabelle indicate.
  Stream<T> _osserva<T>(Set<String> tabelle, Future<T> Function() calcola) =>
      archivio.db.watch('SELECT 1', triggerOnTables: tabelle).asyncMap((_) => calcola());

  /// Spesa netta (positiva) per categoria in uno spazio, tra [da] e [a] esclusa.
  Future<Map<String?, int>> _spese(String spaceId, DateTime da, DateTime a) async {
    final r = await archivio.db.getAll(
      '''
      SELECT s.category_id, -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS spesa
      FROM transactions t
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.space_id = ?
        AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
        AND COALESCE(c.conta_come_spesa, 1) = 1
      GROUP BY s.category_id
    ''',
      [spaceId, _data(da), _data(a)],
    );
    return {for (final x in r) x['category_id'] as String?: x['spesa'] as int};
  }

  /// Spese fisse (positive) del mese per categoria: pagamenti di scadenze
  /// (affitto, bollette, abbonamenti) e categorie di natura fissa.
  Future<Map<String?, int>> _speseFisse(String spaceId, DateTime mese) async {
    final r = await archivio.db.getAll(
      '''
      SELECT s.category_id, -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS spesa
      FROM transactions t
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.space_id = ?
        AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
        AND COALESCE(c.conta_come_spesa, 1) = 1
        AND (t.recurrence_id IS NOT NULL OR c.natura = 'fissa')
      GROUP BY s.category_id
    ''',
      [spaceId, _data(mese), _data(DateTime(mese.year, mese.month + 1))],
    );
    return {for (final x in r) x['category_id'] as String?: x['spesa'] as int};
  }

  /// Scadenze dello spazio ancora da pagare entro fine mese (positive), per categoria.
  Future<Map<String?, int>> _speseAttese(String spaceId, DateTime adesso) async {
    final mie = [
      for (final s in await archivio.scadenze.elenco())
        if (s.spaceId == spaceId && !s.entrata && s.categoryId != null) s,
    ];
    if (mie.isEmpty) return const {};
    final p = Previsione.calcola(
      oggi: adesso,
      al: DateTime(adesso.year, adesso.month + 1, 0),
      saldoOggiCent: 0,
      scadenze: [for (final s in mie) s.prevista],
    );
    final categoria = {for (final s in mie) s.id: s.categoryId};
    final out = <String?, int>{};
    for (final v in p.voci) {
      if (v.importoCent >= 0) continue;
      out.update(categoria[v.scadenzaId], (x) => x - v.importoCent, ifAbsent: () => -v.importoCent);
    }
    return out;
  }

  /// Somma le spese di ogni categoria su se stessa e su tutte quelle sopra.
  Map<String, int> _perRamo(AlberoCategorie albero, Map<String?, int> spese) {
    final out = <String, int>{};
    for (final e in spese.entries) {
      final id = e.key;
      if (id == null) continue;
      for (final c in albero.percorso(id)) {
        out.update(c.id, (v) => v + e.value, ifAbsent: () => e.value);
      }
    }
    return out;
  }

  /// Limiti e spesa del mese per lo spazio, aggiornati in tempo reale.
  Stream<BudgetMese> budget(String spaceId, {DateTime? mese}) => _osserva(const {
    'budgets',
    'budget_lines',
    'transactions',
    'transaction_splits',
    'categories',
    'recurrences',
  }, () => budgetDelMese(spaceId, mese: mese));

  Future<BudgetMese> budgetDelMese(String spaceId, {DateTime? mese}) async {
    final adesso = oggi();
    final m = mese ?? DateTime(adesso.year, adesso.month);
    final albero = await archivio.categorie().first;
    final righe = await archivio.db.getAll(
      '''
      SELECT l.id, l.category_id, l.importo_cent, COALESCE(l.riporto, 0) AS riporto, l.created_at
      FROM budget_lines l
      JOIN budgets b ON b.id = l.budget_id AND b.deleted_at IS NULL
      WHERE l.space_id = ? AND l.deleted_at IS NULL
    ''',
      [spaceId],
    );
    final spese = _perRamo(albero, await _spese(spaceId, m, DateTime(m.year, m.month + 1)));
    final inCorso = adesso.year == m.year && adesso.month == m.month;
    // nel mese in corso: spese fisse gia' pagate (non si proiettano) e quelle ancora attese
    final fisse = inCorso ? _perRamo(albero, await _speseFisse(spaceId, m)) : const <String, int>{};
    final attese = inCorso ? _perRamo(albero, await _speseAttese(spaceId, adesso)) : const <String, int>{};
    // spese dei mesi passati, lette una volta sola per tutti i limiti con riporto
    final passati = <int, Map<String, int>>{};
    Future<Map<String, int>> mesePassato(int indietro) async => passati[indietro] ??= _perRamo(
      albero,
      await _spese(spaceId, DateTime(m.year, m.month - indietro), DateTime(m.year, m.month - indietro + 1)),
    );
    final elenco = <RigaBudget>[];
    for (final r in righe) {
      final categoria = r['category_id'] as String;
      final limite = r['importo_cent'] as int;
      final conRiporto = r['riporto'] == 1;
      var riporto = 0;
      if (conRiporto) {
        // dal mese dopo quello in cui il limite e' nato, al massimo 12 mesi
        final nato = DateTime.tryParse(r['created_at'] as String? ?? '')?.toLocal() ?? m;
        final mesi = ((m.year - nato.year) * 12 + m.month - nato.month).clamp(0, mesiRiporto);
        riporto = riportoBudget(limite, [
          for (var i = mesi; i >= 1; i--) (await mesePassato(i))[categoria] ?? 0,
        ]);
      }
      elenco.add(
        RigaBudget(
          id: r['id'] as String,
          categoryId: categoria,
          nome: albero.percorso(categoria).map((c) => c.nome).join(' › '),
          riporto: conRiporto,
          riportoCent: riporto,
          andamento: AndamentoBudget(
            limiteCent: limite + riporto,
            spesoCent: spese[categoria] ?? 0,
            fissoCent: fisse[categoria] ?? 0,
            attesoCent: attese[categoria] ?? 0,
            mese: m,
            oggi: adesso,
          ),
        ),
      );
    }
    elenco.sort((a, b) => b.andamento.quota.compareTo(a.andamento.quota));
    return BudgetMese(m, elenco);
  }

  /// Imposta (o cambia) il limite mensile di una categoria nello spazio.
  Future<void> impostaLimite({
    required String spaceId,
    required String categoryId,
    required int importoCent,
    bool? riporto,
  }) async {
    final adesso = oggi();
    await archivio.db.writeTransaction((tx) async {
      var budgetId =
          (await tx.getOptional(
                'SELECT id FROM budgets WHERE space_id = ? AND deleted_at IS NULL ORDER BY valido_dal LIMIT 1',
                [spaceId],
              ))?['id']
              as String?;
      if (budgetId == null) {
        budgetId = _uuid.v4();
        await tx.execute(
          "INSERT INTO budgets (id, space_id, nome, modello, valido_dal) VALUES (?, ?, 'Budget mensile', 'categorie', ?)",
          [budgetId, spaceId, _data(DateTime(adesso.year, adesso.month))],
        );
      }
      // sul server (budget, categoria) e' unico anche per le righe tolte: si riusa
      final esistente = await tx.getOptional(
        'SELECT id FROM budget_lines WHERE budget_id = ? AND category_id = ?',
        [budgetId, categoryId],
      );
      if (esistente == null) {
        await tx.execute(
          'INSERT INTO budget_lines (id, space_id, budget_id, category_id, importo_cent, riporto) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          [_uuid.v4(), spaceId, budgetId, categoryId, importoCent, (riporto ?? false) ? 1 : 0],
        );
      } else {
        await tx.execute(
          'UPDATE budget_lines SET importo_cent = ?, riporto = COALESCE(?, riporto), deleted_at = NULL '
          'WHERE id = ?',
          [importoCent, riporto == null ? null : (riporto ? 1 : 0), esistente['id']],
        );
      }
    });
  }

  Future<void> togliLimite(String rigaId) =>
      archivio.db.execute('UPDATE budget_lines SET deleted_at = ? WHERE id = ?', [_adesso(), rigaId]);

  /// Categorie di secondo livello con spesa negli ultimi 3 mesi interi e senza
  /// limite: limite proposto dalla media, dalla piu' pesante.
  Future<List<(Categoria, int)>> suggerimenti(String spaceId) async {
    final adesso = oggi();
    final albero = await archivio.categorie().first;
    final gia = {
      for (final r in await archivio.db.getAll(
        'SELECT category_id FROM budget_lines WHERE space_id = ? AND deleted_at IS NULL',
        [spaceId],
      ))
        r['category_id'] as String,
    };
    final perMese = <Map<String, int>>[
      for (var i = 3; i >= 1; i--)
        _perRamo(
          albero,
          await _spese(
            spaceId,
            DateTime(adesso.year, adesso.month - i),
            DateTime(adesso.year, adesso.month - i + 1),
          ),
        ),
    ];
    final proposte = <(Categoria, int)>[];
    for (final c in albero.perId.values) {
      if (c.livello != 2 || c.tipo != 'spesa' || gia.contains(c.id)) continue;
      // 'Altro' (da categorizzare, rettifiche) non e' un capitolo di spesa
      if (c.chiave?.startsWith('spesa.altro') ?? false) continue;
      // non proporre un ramo gia' coperto da un limite sopra o sotto
      if (albero.percorso(c.id).any((p) => gia.contains(p.id))) continue;
      if (albero.figliDi(c.id).any((f) => gia.contains(f.id))) continue;
      final limite = limiteSuggerito([for (final m in perMese) m[c.id] ?? 0]);
      if (limite != null && limite >= 1000) proposte.add((c, limite));
    }
    proposte.sort((a, b) => b.$2.compareTo(a.$2));
    return proposte;
  }

  /// Tutte le categorie sotto [id] (figli, nipoti...).
  Iterable<Categoria> _discendenti(AlberoCategorie albero, String id) sync* {
    for (final f in albero.figliDi(id)) {
      yield f;
      yield* _discendenti(albero, f.id);
    }
  }

  /// Entrate di un mese normale dello spazio: entrate e versamenti arrivati da
  /// altri spazi negli ultimi 6 mesi, lette come nel piano di risparmio.
  Future<int> _entrateNormali(String spaceId, DateTime m) async {
    final righe = await archivio.db.getAll(
      '''
      SELECT substr(t.data, 1, 7) AS mese, SUM(t.importo_cent) AS totale
      FROM transactions t
      LEFT JOIN transactions o ON o.id = t.giroconto_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.space_id = ? AND t.importo_cent > 0
        AND t.data >= ? AND t.data < ?
        AND (t.tipo = 'entrata' OR (t.tipo = 'giroconto' AND o.space_id IS NOT NULL AND o.space_id != t.space_id))
      GROUP BY mese
    ''',
      [spaceId, _data(DateTime(m.year, m.month - 6)), _data(DateTime(m.year, m.month + 1))],
    );
    final perMese = {for (final r in righe) r['mese'] as String: r['totale'] as int};
    final meseCorrente = _data(m).substring(0, 7);
    final spazio = await archivio.db.getOptional('SELECT tipo FROM spaces WHERE id = ?', [spaceId]);
    // nello spazio personale vale anche l'importo scritto a mano nel piano di risparmio
    if (spazio?['tipo'] == 'personale') {
      return ArchivioPianoRisparmio(
        archivio,
        oggi: oggi,
      ).entrateAbituali(perMese, meseCorrente: meseCorrente);
    }
    return ArchivioPianoRisparmio.entrateNormali(
      perMese,
      meseCorrente: meseCorrente,
      meseParziale: await archivio.meseParziale(),
    );
  }

  /// Dove vanno le entrate di un mese normale dello spazio: spese fisse, limiti,
  /// da mettere da parte e quanto resta libero. [budget] evita di rileggere i limiti.
  Future<AssegnazioneSpazio> assegnazione(String spaceId, {BudgetMese? budget}) async {
    final adesso = oggi();
    final m = DateTime(adesso.year, adesso.month);
    final b = budget ?? await budgetDelMese(spaceId);
    final albero = await archivio.categorie().first;
    final conLimite = {for (final r in b.righe) r.categoryId};
    final coperte = {
      ...conLimite,
      for (final id in conLimite)
        for (final c in _discendenti(albero, id)) c.id,
    };
    final fisse = <Scadenza>[];
    for (final s in await archivio.scadenze.elenco()) {
      if (s.spaceId != spaceId || s.entrata || s.unaTantum) continue;
      final c = s.categoryId;
      // dentro una categoria con un limite: e' gia' contata nel limite
      if (c != null && (coperte.contains(c) || albero.percorso(c).any((p) => conLimite.contains(p.id)))) {
        continue;
      }
      fisse.add(s);
    }
    var obiettivi = 0;
    for (final o in await elencoObiettivi()) {
      if (o.spaceId == spaceId) obiettivi += o.andamento.alMeseCent ?? 0;
    }
    final viaggi = await ArchivioViaggi(archivio, oggi: oggi).previsti();
    final viaggiCent = calcolaAccantonamenti([
      for (final v in viaggi)
        if (v.viaggio.spaceId == spaceId) v.daAccantonare,
    ], oggi: adesso).mensileCent;
    return AssegnazioneSpazio(
      AssegnazioneMese(
        entrateCent: await _entrateNormali(spaceId, m),
        fisseCent: fisse.fold(0, (t, s) => t - s.mensileCent),
        limitiCent: b.righe.fold(0, (t, r) => t + r.limiteBaseCent),
        accantonamentiCent: obiettivi + viaggiCent,
      ),
      fisse: fisse,
      obiettiviCent: obiettivi,
      viaggiCent: viaggiCent,
      riportoCent: b.righe.fold(0, (t, r) => t + r.riportoCent),
    );
  }

  /// Spese del mese in categorie di secondo livello senza un limite (almeno
  /// 10 €), dalla piu' grande: candidate a un limite.
  Future<List<(Categoria, int)>> senzaLimite(String spaceId, {DateTime? mese}) async {
    final adesso = oggi();
    final m = mese ?? DateTime(adesso.year, adesso.month);
    final albero = await archivio.categorie().first;
    final gia = {
      for (final r in await archivio.db.getAll(
        'SELECT category_id FROM budget_lines WHERE space_id = ? AND deleted_at IS NULL',
        [spaceId],
      ))
        r['category_id'] as String,
    };
    final spese = _perRamo(albero, await _spese(spaceId, m, DateTime(m.year, m.month + 1)));
    final out = <(Categoria, int)>[];
    for (final c in albero.perId.values) {
      if (c.livello != 2 || c.tipo != 'spesa') continue;
      if (c.chiave?.startsWith('spesa.altro') ?? false) continue;
      if (albero.percorso(c.id).any((p) => gia.contains(p.id))) continue;
      if (_discendenti(albero, c.id).any((f) => gia.contains(f.id))) continue;
      final speso = spese[c.id] ?? 0;
      if (speso >= 1000) out.add((c, speso));
    }
    out.sort((a, b) => b.$2.compareTo(a.$2));
    return out;
  }

  /// Obiettivi di risparmio di tutti gli spazi, aggiornati in tempo reale.
  Stream<List<Obiettivo>> obiettivi() => _osserva(const {
    'goals',
    'goal_contributions',
    'accounts',
    'transactions',
    'profiles',
  }, elencoObiettivi);

  Future<List<Obiettivo>> elencoObiettivi() async {
    final adesso = oggi();
    final saldi = {for (final c in await archivio.conti().first) c.id: c};
    final goals = await archivio.db.getAll(
      'SELECT * FROM goals WHERE deleted_at IS NULL ORDER BY COALESCE(scadenza, \'9999\'), nome',
    );
    final versamenti = await archivio.db.getAll('''
      SELECT v.goal_id, v.user_id, p.nome, p.email, SUM(v.importo_cent) AS totale
      FROM goal_contributions v LEFT JOIN profiles p ON p.id = v.user_id
      WHERE v.deleted_at IS NULL
      GROUP BY v.goal_id, v.user_id
    ''');
    final io = archivio.utenteId();
    // ritmo degli ultimi 90 giorni: versamenti, o variazione del saldo del conto collegato
    final oggiG = DateTime(adesso.year, adesso.month, adesso.day);
    final da90 = DateTime(oggiG.year, oggiG.month, oggiG.day - 90);
    final recenti = {
      for (final r in await archivio.db.getAll(
        '''
        SELECT goal_id, SUM(importo_cent) AS totale FROM goal_contributions
        WHERE deleted_at IS NULL AND COALESCE(data, substr(created_at, 1, 10)) > ?
        GROUP BY goal_id
      ''',
        [_data(da90)],
      ))
        r['goal_id'] as String: r['totale'] as int,
    };
    final variazioniConti = {
      for (final r in await archivio.db.getAll(
        '''
        SELECT t.account_id, SUM(t.importo_cent) AS totale, MIN(a.data_saldo_iniziale) AS partenza
        FROM transactions t JOIN accounts a ON a.id = t.account_id
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data > ? AND t.data <= ?
        GROUP BY t.account_id
      ''',
        [_data(da90), _data(oggiG)],
      ))
        r['account_id'] as String: (r['totale'] as int, DateTime.tryParse('${r['partenza']}')),
    };
    int giorniDa(DateTime? inizio) {
      if (inizio == null) return 90;
      final g = giorniTra(inizio, oggiG);
      return g < 90 ? g : 90;
    }

    return [
      for (final g in goals)
        () {
          final per = <String, int>{};
          for (final v in versamenti.where((v) => v['goal_id'] == g['id'])) {
            final chi = v['user_id'] == io
                ? 'Tu'
                : (v['nome'] as String?)?.trim().isNotEmpty == true
                ? v['nome'] as String
                : (v['email'] as String?)?.split('@').first ?? 'Altri';
            per.update(chi, (x) => x + (v['totale'] as int), ifAbsent: () => v['totale'] as int);
          }
          final conto = saldi[g['account_id']];
          final versato = conto?.saldoCent ?? per.values.fold<int>(0, (t, v) => t + v);
          final scadenza = DateTime.tryParse(g['scadenza'] as String? ?? '');
          final creato = DateTime.tryParse(g['created_at'] as String? ?? '')?.toLocal();
          final int? ritmo;
          if (conto != null) {
            final (variazione, partenza) = variazioniConti[conto.id] ?? (0, null);
            ritmo = ritmoMensile(variazioneCent: variazione, giorni: giorniDa(partenza));
          } else {
            ritmo = ritmoMensile(variazioneCent: recenti[g['id']] ?? 0, giorni: giorniDa(creato));
          }
          return Obiettivo(
            id: g['id'] as String,
            spaceId: g['space_id'] as String,
            nome: g['nome'] as String? ?? '',
            scadenza: scadenza,
            accountId: conto?.id,
            conto: conto?.nome,
            contoTipo: conto?.tipo,
            perPersona: conto == null ? per : const {},
            andamento: AndamentoObiettivo(
              obiettivoCent: g['importo_obiettivo_cent'] as int? ?? 0,
              versatoCent: versato,
              scadenza: scadenza,
              inizio: creato,
              oggi: adesso,
              ritmoMensileCent: ritmo,
            ),
          );
        }(),
    ];
  }

  Future<String> salvaObiettivo({
    String? id,
    required String spaceId,
    required String nome,
    required int importoCent,
    DateTime? scadenza,
    String? accountId,
  }) async {
    final nuovo = id ?? _uuid.v4();
    if (id == null) {
      await archivio.db.execute(
        'INSERT INTO goals (id, space_id, nome, importo_obiettivo_cent, scadenza, account_id, priorita, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?, 3, ?)',
        [
          nuovo,
          spaceId,
          nome.trim(),
          importoCent,
          scadenza == null ? null : _data(scadenza),
          accountId,
          _adesso(),
        ],
      );
    } else {
      await archivio.db.execute(
        'UPDATE goals SET nome = ?, importo_obiettivo_cent = ?, scadenza = ?, account_id = ? WHERE id = ?',
        [nome.trim(), importoCent, scadenza == null ? null : _data(scadenza), accountId, id],
      );
    }
    return nuovo;
  }

  /// Registra un versamento (negativo = prelievo) verso un obiettivo.
  Future<void> versa({
    required String goalId,
    required String spaceId,
    required int importoCent,
    DateTime? data,
  }) => archivio.db.execute(
    'INSERT INTO goal_contributions (id, space_id, goal_id, user_id, importo_cent, data) VALUES (?, ?, ?, ?, ?, ?)',
    [_uuid.v4(), spaceId, goalId, archivio.utenteId(), importoCent, _data(data ?? oggi())],
  );

  Future<void> eliminaObiettivo(String id) =>
      archivio.db.execute('UPDATE goals SET deleted_at = ? WHERE id = ?', [_adesso(), id]);
}

/// Obiettivo che e' il fondo di emergenza (dal nome: "Fondo emergenza", "Imprevisti").
bool obiettivoFondoEmergenza(String nome) {
  final n = nome.toLowerCase();
  return n.contains('emergenz') || n.contains('imprevist');
}

/// Conti deposito e salvadanai legati a un obiettivo che non e' il fondo di
/// emergenza: quei soldi sono per l'obiettivo (vacanze, auto) e non contano
/// nel fondo di emergenza, altrimenti varrebbero due volte.
Future<Set<String>> contiPerObiettivi(Archivio archivio) async => {
  for (final r in await archivio.db.getAll(
    'SELECT g.account_id, g.nome FROM goals g JOIN accounts a ON a.id = g.account_id '
    "WHERE g.deleted_at IS NULL AND a.deleted_at IS NULL AND a.tipo IN ('risparmio', 'salvadanaio')",
  ))
    if (!obiettivoFondoEmergenza('${r['nome'] ?? ''}')) r['account_id'] as String,
};
