import 'dart:async';

import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';
import 'notifiche.dart';
import 'piano_risparmio.dart';
import 'registro.dart';
import 'viaggi.dart';

/// Impostazioni degli avvisi su questo dispositivo e movimenti da valutare.
class ArchivioAvvisi {
  ArchivioAvvisi(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  static const _nuovi = 'avvisi_nuovi';
  static const _grande = 'avvisi_spesa_grande';
  static const _cointestato = 'avvisi_cointestato';
  static const _doppi = 'avvisi_doppi';
  static const _budget = 'avvisi_budget';
  static const _coppia = 'avvisi_resoconto_coppia';
  static const _settimana = 'avvisi_settimana';
  static const _amici = 'avvisi_amici';
  static const _garanzie = 'avvisi_garanzie';
  static const _risparmi = 'avvisi_risparmi';
  static const _meseFinito = 'avvisi_mese';
  static const _inizio = 'avvisi_inizio';
  static const _sfondo = 'banca_in_sfondo';

  /// Solo i movimenti di questi ultimi giorni possono dare un avviso.
  static const finestra = 7;

  /// Il resoconto di coppia arriva entro questo giorno del mese.
  static const giorniResocontoCoppia = 5;

  Future<String?> _leggi(String chiave) async =>
      (await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [chiave]))?['valore']
          as String?;

  Future<void> _scrivi(String chiave, String valore) => archivio.db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [chiave]);
    await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [chiave, valore]);
  });

  Future<SoglieAvvisi> soglie() async {
    const base = SoglieAvvisi();
    return SoglieAvvisi(
      nuoviMovimenti: await _leggi(_nuovi) != '0',
      spesaGrandeCent: int.tryParse(await _leggi(_grande) ?? '') ?? base.spesaGrandeCent,
      cointestatoCent: int.tryParse(await _leggi(_cointestato) ?? '') ?? base.cointestatoCent,
      addebitiDoppi: await _leggi(_doppi) != '0',
      budget: await _leggi(_budget) != '0',
      resocontoCoppia: await _leggi(_coppia) != '0',
      riepilogoSettimana: await _leggi(_settimana) != '0',
      amici: await _leggi(_amici) != '0',
      garanzie: await _leggi(_garanzie) != '0',
      risparmi: await _leggi(_risparmi) != '0',
      riepilogoMese: await _leggi(_meseFinito) != '0',
    );
  }

  /// Tutte le soglie in una sola transazione: un cambio veloce dopo l'altro
  /// non lascia mai le impostazioni a meta'.
  Future<void> impostaSoglie(SoglieAvvisi s) => archivio.db.writeTransaction((tx) async {
    for (final (chiave, valore) in [
      (_nuovi, s.nuoviMovimenti ? '1' : '0'),
      (_grande, '${s.spesaGrandeCent}'),
      (_cointestato, '${s.cointestatoCent}'),
      (_doppi, s.addebitiDoppi ? '1' : '0'),
      (_budget, s.budget ? '1' : '0'),
      (_coppia, s.resocontoCoppia ? '1' : '0'),
      (_settimana, s.riepilogoSettimana ? '1' : '0'),
      (_amici, s.amici ? '1' : '0'),
      (_garanzie, s.garanzie ? '1' : '0'),
      (_risparmi, s.risparmi ? '1' : '0'),
      (_meseFinito, s.riepilogoMese ? '1' : '0'),
    ]) {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [chiave]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [chiave, valore]);
    }
  });

  /// Riepiloghi dei viaggi in corso o finiti da al massimo una settimana (per gli avvisi del budget).
  Future<List<RiepilogoViaggio>> viaggiDaControllare() async {
    final o = oggi();
    final limite = DateTime(o.year, o.month, o.day - 7);
    final v = ArchivioViaggi(archivio, oggi: oggi);
    return [
      for (final x in await v.elenco())
        if (x.budgetCent != null && !x.dal.isAfter(o) && !x.al.isBefore(limite)) await v.riepilogo(x),
    ];
  }

  /// Resoconto di coppia del mese finito, nei primi giorni del mese nuovo.
  Future<Avviso?> resocontoCoppia() async {
    final o = oggi();
    if (o.day > giorniResocontoCoppia) return null;
    final r = await archivio.coppia.resoconto(DateTime(o.year, o.month - 1));
    final io = archivio.utenteId();
    return r == null || io == null ? null : avvisoResocontoCoppia(r, io: io);
  }

  /// Riepilogo della settimana appena finita, la domenica sera (o il lunedi' mattina).
  Future<Avviso?> riepilogoSettimana() async {
    final lunedi = settimanaDaRiassumere(oggi());
    return lunedi == null ? null : avvisoRiepilogoSettimana(await datiSettimana(lunedi));
  }

  /// Spese della settimana che comincia [lunedi], confronto con quella prima,
  /// categorie piu' pesanti, budget del mese e spese dei 7 giorni dopo.
  Future<RiepilogoSettimana> datiSettimana(DateTime lunedi) async {
    String g(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final inizio = DateTime(lunedi.year, lunedi.month, lunedi.day);
    final prima = DateTime(inizio.year, inizio.month, inizio.day - 7);
    final fine = DateTime(inizio.year, inizio.month, inizio.day + 7);
    final dopo = DateTime(inizio.year, inizio.month, inizio.day + 14);
    final totali = await archivio.db.get(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN t.data >= ?1 AND t.tipo IN ('uscita', 'rimborso') THEN -t.importo_cent ELSE 0 END), 0) AS speso,
        COALESCE(SUM(CASE WHEN t.data < ?1 AND t.tipo IN ('uscita', 'rimborso') THEN -t.importo_cent ELSE 0 END), 0) AS prima,
        COALESCE(SUM(CASE WHEN t.data >= ?1 AND t.tipo = 'entrata' THEN t.importo_cent ELSE 0 END), 0) AS entrate
      FROM transactions t
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ?2 AND t.data < ?3
      ''',
      [g(inizio), g(prima), g(fine)],
    );
    final ordinate = await _categoriePiuPesanti(g(inizio), g(fine));

    final prossime = <(String, DateTime, int)>[];
    for (final s in await archivio.scadenze.elenco()) {
      final p = s.stato.prossima;
      if (s.entrata || p == null || p.isBefore(fine) || !p.isBefore(dopo)) continue;
      prossime.add((s.nome, p, -s.importoCent));
    }
    prossime.sort((a, b) => a.$2.compareTo(b.$2));

    var superati = 0, attenzione = 0;
    for (final b in await budget()) {
      final a = b.andamento;
      if (a.limiteCent <= 0) continue;
      if (a.spesoCent > a.limiteCent) {
        superati++;
      } else if (a.spesoCent * 10 >= a.limiteCent * 8) {
        attenzione++;
      }
    }
    return RiepilogoSettimana(
      lunedi: inizio,
      spesoCent: totali['speso'] as int,
      spesoPrimaCent: totali['prima'] as int,
      entrateCent: totali['entrate'] as int,
      categorie: ordinate,
      prossime: prossime,
      budgetSuperati: superati,
      budgetAttenzione: attenzione,
    );
  }

  /// Spesa per categoria principale tra [dal] (compreso) e [al] (escluso),
  /// dalla piu' pesante.
  Future<List<(String, int)>> _categoriePiuPesanti(String dal, String al) async {
    final perCategoria = await archivio.db.getAll(
      '''
      SELECT s.category_id, -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS spesa
      FROM transactions t
      $leftJoinSplits
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato'
        AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
        AND COALESCE(c.conta_come_spesa, 1) = 1 AND s.category_id IS NOT NULL
      GROUP BY s.category_id
      ''',
      [dal, al],
    );
    final albero = await archivio.categorie().first;
    final categorie = <String, int>{};
    for (final x in perCategoria) {
      final percorso = albero.percorso(x['category_id'] as String);
      if (percorso.isEmpty) continue;
      final spesa = x['spesa'] as int;
      categorie.update(percorso.first.nome, (v) => v + spesa, ifAbsent: () => spesa);
    }
    return [
      for (final e in categorie.entries)
        if (e.value > 0) (e.key, e.value),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// Riepilogo del mese finito, nei primi giorni del mese nuovo.
  Future<Avviso?> riepilogoMese() async {
    final mese = meseDaRiassumere(oggi());
    return mese == null ? null : avvisoRiepilogoMese(await datiMese(mese));
  }

  /// Entrate, spese (e confronto col mese prima), soldi messi da parte,
  /// interessi dei depositi e categorie piu' pesanti del mese [mese], di tutti i conti.
  Future<RiepilogoMese> datiMese(DateTime mese) async {
    String g(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final inizio = DateTime(mese.year, mese.month);
    final fine = DateTime(mese.year, mese.month + 1);
    final prima = DateTime(mese.year, mese.month - 1);
    Future<TotaliMese> totali(DateTime dal, DateTime al) async => totaliDaRiga(
      await archivio.db.get(
        '''
        SELECT $sqlTotali
        FROM transactions t
        $sqlUnioneCategorie
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data < ?
        ''',
        [g(dal), g(al)],
      ),
    );
    final questo = await totali(inizio, fine);
    final precedente = await totali(prima, inizio);
    // giroconti netti verso depositi, salvadanai e investimenti; le correzioni di saldo
    // scritte dall'app (valore del deposito, prezzi dei titoli, allineamenti) non contano
    final versoRisparmi =
        (await archivio.db.get(
              '''
      SELECT COALESCE(SUM(t.importo_cent), 0) AS totale
      FROM transactions t JOIN accounts a ON a.id = t.account_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'giroconto'
        AND a.tipo IN ('risparmio', 'salvadanaio', 'investimenti')
        AND ${sqlSenzaCorrezioniSaldo()} AND t.data >= ? AND t.data < ?
      ''',
              [...descrizioniCorrezioneSaldo, g(inizio), g(fine)],
            ))['totale']
            as int;
    final interessi =
        (await archivio.db.get(
              '''
      SELECT COALESCE(SUM(s.importo_cent), 0) AS totale
      FROM transactions t JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'entrata'
        AND s.category_id = ? AND t.data >= ? AND t.data < ?
      ''',
              [idCategoria('entrata.patrimonio.rendimenti.interessi_sul_conto'), g(inizio), g(fine)],
            ))['totale']
            as int;
    final messi = questo.accantonatoCent + versoRisparmi;
    return RiepilogoMese(
      mese: inizio,
      entrateCent: questo.entrateCent,
      usciteCent: questo.usciteCent,
      usciteMesePrimaCent: precedente.usciteCent,
      messiDaParteCent: messi < 0 ? 0 : messi,
      interessiCent: interessi,
      categorie: await _categoriePiuPesanti(g(inizio), g(fine)),
    );
  }

  /// Aggiornare la banca e controllare gli avvisi anche ad app chiusa (Android, di default sì).
  Future<bool> inSfondo() async => await _leggi(_sfondo) != '0';
  Future<void> impostaInSfondo(bool attivo) => _scrivi(_sfondo, attivo ? '1' : '0');

  /// Se gli avvisi sono gia' partiti su questo dispositivo.
  Future<bool> avviati() async => await _leggi(_inizio) != null;
  Future<void> segnaAvviati() => _scrivi(_inizio, DateTime.now().toIso8601String());

  String _dal(int giorni) {
    final d = oggi();
    final g = DateTime(d.year, d.month, d.day - giorni);
    return '${g.year.toString().padLeft(4, '0')}-${g.month.toString().padLeft(2, '0')}-${g.day.toString().padLeft(2, '0')}';
  }

  Future<List<MovimentoAvviso>> _movimenti({required bool soloNuovi, required int giorni}) async {
    final io = archivio.utenteId();
    final r = await archivio.db.getAll(
      '''
      SELECT t.id, t.account_id, t.data, t.importo_cent, t.tipo, t.recurrence_id, t.created_by,
             COALESCE(t.descrizione, '') AS descrizione,
             (t.import_hash IS NOT NULL OR t.import_batch_id IS NOT NULL) AS da_banca,
             a.nome AS conto, s.tipo AS tipo_spazio, p.nome AS chi
      FROM transactions t
      JOIN accounts a ON a.id = t.account_id
      JOIN spaces s ON s.id = t.space_id
      LEFT JOIN profiles p ON p.id = t.created_by
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ?
        ${soloNuovi ? "AND NOT EXISTS (SELECT 1 FROM promemoria_mostrati v WHERE v.id = 'valutato:' || t.id)" : ''}
      ORDER BY t.data, t.id
      ''',
      [_dal(giorni)],
    );
    return [
      for (final x in r)
        () {
          final manuale = x['da_banca'] != 1;
          final autore = x['created_by'] as String?;
          // "dell'altra persona": tutto tranne quello che ho inserito io a mano
          final mio = manuale && (autore == null || autore == io);
          return MovimentoAvviso(
            id: x['id'] as String,
            accountId: x['account_id'] as String,
            conto: x['conto'] as String? ?? '',
            data: DateTime.parse(x['data'] as String),
            importoCent: x['importo_cent'] as int,
            descrizione: x['descrizione'] as String,
            tipo: x['tipo'] as String? ?? 'uscita',
            cointestato: x['tipo_spazio'] == 'condiviso',
            daBanca: !manuale,
            diAltri: !mio,
            chi: manuale && autore != null && autore != io ? x['chi'] as String? : null,
            scadenza: x['recurrence_id'] != null,
          );
        }(),
    ];
  }

  /// Movimenti degli ultimi giorni non ancora valutati.
  Future<List<MovimentoAvviso>> daValutare() => _movimenti(soloNuovi: true, giorni: finestra);

  /// Tutti i movimenti degli ultimi giorni (per gli addebiti doppi).
  Future<List<MovimentoAvviso>> recenti() => _movimenti(soloNuovi: false, giorni: finestra + 3);

  Future<void> segnaValutati(Iterable<String> ids) =>
      archivio.promemoria.segnaMostrati(ids.map((id) => 'valutato:$id'));

  /// Limiti di budget del mese in tutti gli spazi.
  Future<List<BudgetAvviso>> budget() async {
    final spazi = await archivio.db.getAll(
      'SELECT id, nome, tipo FROM spaces WHERE deleted_at IS NULL ORDER BY tipo DESC, nome',
    );
    final out = <BudgetAvviso>[];
    for (final s in spazi) {
      final mese = await archivio.piani.budgetDelMese(s['id'] as String, mese: _mese());
      for (final r in mese.righe) {
        out.add(
          BudgetAvviso(
            id: r.id,
            nome: r.nome,
            andamento: r.andamento,
            spazio: s['tipo'] == 'condiviso' ? s['nome'] as String? : null,
          ),
        );
      }
    }
    return out;
  }

  DateTime _mese() {
    final d = oggi();
    return DateTime(d.year, d.month);
  }
}

/// Guarda i movimenti che arrivano (dalla banca, dagli estratti, dall'altra
/// persona) e i budget, e avvisa: spese grandi, spese sul conto cointestato,
/// addebiti doppi, budget all'80% o superati, riepilogo dei movimenti nuovi
/// e, la domenica sera, quello della settimana.
class GestoreAvvisi {
  GestoreAvvisi(
    this.archivio,
    this.canale, {
    bool Function()? pronto,
    bool Function()? inPrimoPiano,
    DateTime Function()? oggi,
  }) : _pronto = pronto ?? (() => archivio.db.currentStatus.hasSynced ?? false),
       _inPrimoPiano = inPrimoPiano ?? (() => false),
       avvisi = ArchivioAvvisi(archivio, oggi: oggi);

  final Archivio archivio;
  final CanaleNotifiche canale;
  final ArchivioAvvisi avvisi;

  /// Se i dati sono arrivati dal server: prima non si sa cosa e' davvero nuovo.
  final bool Function() _pronto;

  /// Con l'app aperta il riepilogo dei movimenti nuovi non serve.
  final bool Function() _inPrimoPiano;

  /// Massimo di notifiche in una volta: le altre restano nell'app.
  static const massimo = 4;

  StreamSubscription<void>? _ascolto;
  Timer? _attesa;
  Timer? _orologio;
  Future<List<Avviso>>? _inCorso;

  void avvia() {
    _ascolto ??= archivio.db
        .watch(
          'SELECT 1',
          triggerOnTables: const {
            'transactions',
            'transaction_splits',
            'budget_lines',
            'friend_loans',
            'warranties',
          },
        )
        .listen((_) => _programma());
    // con l'app aperta e nessun movimento nuovo il riepilogo della domenica arriva lo stesso
    _orologio ??= Timer.periodic(const Duration(minutes: 30), (_) => _programma());
  }

  void ferma() {
    _ascolto?.cancel();
    _attesa?.cancel();
    _orologio?.cancel();
    _ascolto = null;
    _orologio = null;
  }

  // durante un import o una sincronizzazione arrivano molte modifiche di fila
  void _programma() {
    _attesa?.cancel();
    _attesa = Timer(const Duration(seconds: 3), () => unawaited(controlla()));
  }

  /// Valuta i movimenti nuovi e i budget, mostra gli avvisi e li restituisce.
  Future<List<Avviso>> controlla() => _inCorso ??= _controlla().whenComplete(() => _inCorso = null);

  Future<List<Avviso>> _controlla() async {
    try {
      if (archivio.utenteId() == null || !_pronto()) return const [];
      final nuovi = await avvisi.daValutare();
      if (!await avvisi.avviati()) {
        // prima volta su questo dispositivo: quello che c'e' gia' non e' una novita'
        await avvisi.segnaValutati(nuovi.map((m) => m.id));
        await avvisi.segnaAvviati();
        return const [];
      }
      final soglie = await avvisi.soglie();
      final elenco = <Avviso>[
        if (nuovi.isNotEmpty)
          ...avvisiMovimenti(
            nuovi: nuovi,
            recenti: await avvisi.recenti(),
            soglie: soglie,
            riepilogoNuovi: !_inPrimoPiano(),
          ),
        if (soglie.budget) ...avvisiBudget(await avvisi.budget(), mese: avvisi._mese()),
        if (soglie.resocontoCoppia) ?await avvisi.resocontoCoppia(),
        if (soglie.riepilogoSettimana) ?await avvisi.riepilogoSettimana(),
        if (soglie.riepilogoMese) ?await avvisi.riepilogoMese(),
        if (soglie.amici) ...avvisiAmici(await archivio.amici.elenco(), oggi: avvisi.oggi()),
        if (soglie.amici) ...avvisiRestituzioni(await archivio.amici.restituzioni()),
        if (soglie.garanzie) ...avvisiGaranzie(await archivio.garanzie.elenco(), oggi: avvisi.oggi()),
        if (soglie.budget) ...avvisiViaggi(await avvisi.viaggiDaControllare()),
        if (soglie.risparmi) ...await ArchivioPianoRisparmio(archivio, oggi: avvisi.oggi).avvisi(),
      ];
      final p = archivio.promemoria;
      final gia = await p.giaMostrati(elenco.map((a) => 'avviso:${a.chiave}'));
      final daMostrare = [
        for (final a in elenco)
          if (!gia.contains('avviso:${a.chiave}')) a,
      ];
      for (final a in daMostrare.take(massimo)) {
        await canale.mostra(a.id, a.titolo, a.testo, avviso: true);
      }
      await p.segnaMostrati(daMostrare.map((a) => 'avviso:${a.chiave}'));
      await avvisi.segnaValutati(nuovi.map((m) => m.id));
      return daMostrare;
    } catch (e, st) {
      // un avviso mancato non deve fermare l'app
      Registro.errore('Avvisi non controllati', e, st);
      return const [];
    }
  }
}
