import 'aiuti/tutto_archivio.dart';

void main() {
  preparaBanco();

  test('scadenze: proposte dai movimenti, pagamenti collegati, import, eliminazione', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    final scadenze = ArchivioScadenze(db, utenteId: () => utente, oggi: () => DateTime(2026, 12, 8));
    var n = 0;
    Future<void> movimento(String data, int cent, String descrizione, {String tipo = 'uscita', String? note}) =>
        db.execute(
          'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, importo_eur_cent, '
          "descrizione, note) VALUES (?, ?, ?, ?, 'registrato', ?, ?, ?, ?, ?)",
          ['t${n++}', personale, conto, tipo, data, cent, cent, descrizione, note],
        );
    for (final m in ['08', '09', '10', '11']) {
      await movimento('2026-$m-12', -799, 'Google');
      await movimento('2026-$m-01', -65000, 'Mario Bianchi', note: 'Affitto $m');
    }
    await movimento('2026-07-20', -8540, 'Enel Energia');
    await movimento('2026-09-19', -10210, 'Enel Energia');
    await movimento('2026-11-20', -9330, 'Enel Energia');

    final proposte = await scadenze.proposte();
    expect(proposte.map((p) => p.nome).toSet(), {'Google', 'Mario Bianchi', 'Enel Energia'});
    final google = proposte.firstWhere((p) => p.nome == 'Google');

    final (idGoogle, collegati) = await scadenze.salva(
      spaceId: personale,
      tipo: 'abbonamento',
      nome: 'Google One',
      importoCent: google.importoCent,
      importoStimato: false,
      frequenza: google.frequenza,
      inizio: google.prossima!,
      accountId: conto,
      testo: google.testo,
      movimentiDaCollegare: google.movimenti,
    );
    expect(collegati, 4);

    // affitto inserito a mano: il testo si trova nelle note dei bonifici
    final (_, affitti) = await scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -65000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 12, 1),
      accountId: conto,
      testo: 'affitto',
    );
    expect(affitti, 4);

    var elenco = await scadenze.scadenze().first;
    // per prossima data: l'affitto del 1 dicembre non risulta pagato e viene prima
    expect(elenco.map((x) => x.nome), ['Affitto', 'Google One']);
    final g = elenco[1];
    expect(g.stato.stato, StatoPagamento.inRegola);
    expect(g.stato.prossima, DateTime(2026, 12, 12));
    expect(g.numeroPagamenti, 4);
    expect(g.conto, 'Revolut personale');
    expect(g.mensileCent, -799);
    expect(elenco[0].stato.stato, StatoPagamento.daVerificare);
    expect(elenco[0].stato.scadenzaAperta, DateTime(2026, 12, 1));

    // non vengono piu' proposte
    expect((await scadenze.proposte()).map((p) => p.nome), ['Enel Energia']);

    // l'import riconosce i pagamenti di Google
    final altro = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: conto},
      nomeFile: 'estratto.csv',
    );
    expect(altro.collegatiScadenze, 1); // la spesa Google, non il rimborso
    final pagamenti = await db.getAll('SELECT COUNT(*) AS n FROM transactions WHERE recurrence_id = ?', [idGoogle]);
    expect(pagamenti.single['n'], 5);

    // verso il server la regola di ricorrenza parte come testo RRULE
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori['recurrences']!.first['rrule'], 'FREQ=MONTHLY;BYMONTHDAY=12');

    await scadenze.elimina(idGoogle);
    elenco = await scadenze.scadenze().first;
    expect(elenco.map((x) => x.nome), ['Affitto']);
    final scollegati = await db.getAll('SELECT COUNT(*) AS n FROM transactions WHERE recurrence_id = ?', [idGoogle]);
    expect(scollegati.single['n'], 0);
  });

  test('budget del mese: speso nel ramo della categoria, limite riusato dopo averlo tolto', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: conto},
      nomeFile: 'estratto.csv',
    );
    // rami delle categorie dei costi bancari (come arrivano dal server)
    for (final (chiave, parent, livello) in [
      ('spesa.finanza', null, 1),
      ('spesa.finanza.costi_bancari', 'spesa.finanza', 2),
      (CategoriePredefinite.canoneConto, 'spesa.finanza.costi_bancari', 3),
      (CategoriePredefinite.commissioniBonifico, 'spesa.finanza.costi_bancari', 3),
      (CategoriePredefinite.commissioniPrelievo, 'spesa.finanza.costi_bancari', 3),
      (CategoriePredefinite.commissioniCambio, 'spesa.finanza.costi_bancari', 3),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave],
      );
    }
    final spese = await archivio.spesePerCategoria(DateTime(2026, 11)).first;
    final bancari = [
      CategoriePredefinite.canoneConto,
      CategoriePredefinite.commissioniBonifico,
      CategoriePredefinite.commissioniPrelievo,
      CategoriePredefinite.commissioniCambio,
    ].fold<int>(0, (t, k) => t + (spese[idCategoria(k)] ?? 0));
    expect(bancari, greaterThanOrEqualTo(999));

    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 11, 20));
    final ramo = idCategoria('spesa.finanza.costi_bancari');
    await piani.impostaLimite(spaceId: personale, categoryId: ramo, importoCent: 2000);
    await piani.impostaLimite(
      spaceId: personale,
      categoryId: idCategoria(CategoriePredefinite.canoneConto),
      importoCent: 500,
    );
    var b = await piani.budgetDelMese(personale);
    expect(b.mese, DateTime(2026, 11));
    expect(b.righe, hasLength(2));
    final riga = b.righe.firstWhere((r) => r.categoryId == ramo);
    expect(riga.andamento.spesoCent, bancari);
    expect(riga.nome, 'spesa.finanza › spesa.finanza.costi_bancari');
    final canone = b.righe.firstWhere((r) => r.categoryId != ramo);
    expect(canone.andamento.stato, StatoBudget.superato); // 9,99 € su 5 €
    expect(b.righe.first, canone, reason: 'prima le categorie piu\' vicine al limite');

    await piani.togliLimite(riga.id);
    expect((await piani.budgetDelMese(personale)).righe, hasLength(1));
    await piani.impostaLimite(spaceId: personale, categoryId: ramo, importoCent: 3000);
    final righe = await db.getAll('SELECT id, importo_cent, deleted_at FROM budget_lines WHERE category_id = ?', [
      ramo,
    ]);
    expect(righe, hasLength(1));
    expect(righe.single['id'], riga.id);
    expect(righe.single['importo_cent'], 3000);
    expect(righe.single['deleted_at'], isNull);
    expect((await db.getAll('SELECT id FROM budgets')), hasLength(1));

    // a dicembre i limiti proposti guardano settembre, ottobre e novembre
    final dopo = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 8));
    expect((await dopo.suggerimenti(personale)).map((s) => s.$1.id), isNot(contains(ramo)));
    await piani.togliLimite(riga.id);
    for (final r in (await piani.budgetDelMese(personale)).righe) {
      await piani.togliLimite(r.id);
    }
    final proposte = await dopo.suggerimenti(personale);
    if (bancari >= 3000) {
      expect(proposte.map((s) => s.$1.id), contains(ramo));
    }

    // cosa arriva al server
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori['budgets']!.first['modello'], 'categorie');
    expect(scrittore.valori['budget_lines']!.first['riporto'], 0);
  });

  test('budget: affitto gia\' pagato non proiettato, bolletta attesa stimata dai pagamenti', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    for (final (chiave, parent, livello, natura) in [
      ('spesa.casa', null, 1, null),
      ('spesa.casa.abitazione', 'spesa.casa', 2, 'fissa'),
      ('spesa.casa.abitazione.affitto', 'spesa.casa.abitazione', 3, 'fissa'),
      ('spesa.casa.utenze', 'spesa.casa', 2, 'variabile_ricorrente'),
      ('spesa.casa.utenze.luce', 'spesa.casa.utenze', 3, 'variabile_ricorrente'),
      ('spesa.casa.manutenzione', 'spesa.casa', 2, 'variabile'),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, natura) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave, natura],
      );
    }
    Future<String> uscita(DateTime data, int cent, String chiave) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: data,
      descrizione: chiave,
      categoryId: idCategoria(chiave),
    );
    final luce = [
      await uscita(DateTime(2026, 9, 20), 5000, 'spesa.casa.utenze.luce'),
      await uscita(DateTime(2026, 10, 20), 6000, 'spesa.casa.utenze.luce'),
      await uscita(DateTime(2026, 11, 20), 7000, 'spesa.casa.utenze.luce'),
    ];
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'bolletta',
      nome: 'Luce',
      importoCent: -4000,
      importoStimato: true,
      frequenza: const Frequenza(UnitaFrequenza.mese, giorno: 20),
      inizio: DateTime(2026, 9, 20),
      accountId: conto,
      categoryId: idCategoria('spesa.casa.utenze.luce'),
      movimentiDaCollegare: luce,
    );
    await uscita(DateTime(2026, 12, 1), 70000, 'spesa.casa.abitazione.affitto');
    await uscita(DateTime(2026, 12, 6), 5000, 'spesa.casa.manutenzione');

    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 10));
    await piani.impostaLimite(spaceId: personale, categoryId: idCategoria('spesa.casa'), importoCent: 100000);
    final casa = (await piani.budgetDelMese(personale)).righe.single.andamento;
    expect(casa.spesoCent, 75000);
    // 700 € fissi + 50 € variabili proiettati sui 21 giorni che restano (+105 €)
    // + la luce del 20 stimata come la media degli ultimi 3 pagamenti (60 €)
    expect(casa.previstoCent, 75000 + 10500 + 6000);
    expect(casa.stato, StatoBudget.ok);
  });

  test('budget con riporto: avanzi e sforamenti dei mesi passati si sommano al limite', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final svago = idCategoria('spesa.svago_prova');
    await db.execute(
      'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) '
      "VALUES (?, NULL, 1, 'spesa', 'Svago', 'spesa.svago_prova')",
      [svago],
    );
    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 10));
    await piani.impostaLimite(spaceId: personale, categoryId: svago, importoCent: 10000, riporto: true);
    // il limite e' nato a ottobre (la data arriva dal server)
    await db.execute("UPDATE budget_lines SET created_at = '2026-10-03T08:00:00Z'");
    for (final (data, importo) in [
      (DateTime(2026, 10, 5), 6000),
      (DateTime(2026, 11, 7), 12000),
      (DateTime(2026, 12, 2), 3000),
    ]) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: importo,
        data: data,
        descrizione: 'Cinema',
        categoryId: svago,
      );
    }
    final riga = (await piani.budgetDelMese(personale)).righe.single;
    // ottobre +40, novembre -20: restano 20 euro in piu' a dicembre
    expect(riga.riporto, isTrue);
    expect(riga.riportoCent, 2000);
    expect(riga.limiteBaseCent, 10000);
    expect((riga.andamento.limiteCent, riga.andamento.spesoCent), (12000, 3000));

    // senza riporto conta solo il limite del mese
    await piani.impostaLimite(spaceId: personale, categoryId: svago, importoCent: 10000, riporto: false);
    final senza = (await piani.budgetDelMese(personale)).righe.single;
    expect((senza.riporto, senza.riportoCent, senza.andamento.limiteCent), (false, 0, 10000));
    // cambiare solo l'importo lascia la scelta com'era
    await piani.impostaLimite(spaceId: personale, categoryId: svago, importoCent: 9000);
    expect((await piani.budgetDelMese(personale)).righe.single.riporto, isFalse);
  });

  test('obiettivi: versamenti per persona, prelievi, conto collegato', () async {
    final personale = await spazioPersonale();
    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 8));
    final id = await piani.salvaObiettivo(
      spaceId: personale,
      nome: ' Viaggio ',
      importoCent: 120000,
      scadenza: DateTime(2027, 5, 31),
    );
    await piani.versa(goalId: id, spaceId: personale, importoCent: 30000);
    await piani.versa(goalId: id, spaceId: personale, importoCent: -5000);
    var o = (await piani.elencoObiettivi()).single;
    expect(o.nome, 'Viaggio');
    expect(o.andamento.versatoCent, 25000);
    expect(o.perPersona, {'Tu': 25000});
    expect(o.andamento.mesiRimasti, 6);
    expect(o.andamento.alMeseCent, 15834);

    final conto = await archivio.creaConto(spaceId: personale, nome: 'Salvadanaio', tipo: 'risparmio');
    await db.execute('UPDATE accounts SET saldo_iniziale_cent = 40000 WHERE id = ?', [conto]);
    await piani.salvaObiettivo(
      id: id,
      spaceId: personale,
      nome: 'Viaggio',
      importoCent: 120000,
      scadenza: DateTime(2027, 5, 31),
      accountId: conto,
    );
    o = (await piani.elencoObiettivi()).single;
    expect(o.conto, 'Salvadanaio');
    expect(o.andamento.versatoCent, 40000);
    expect(o.perPersona, isEmpty);

    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori['goal_contributions'], hasLength(2));
    expect(scrittore.valori['goal_contributions']!.first['user_id'], utente);

    await piani.eliminaObiettivo(id);
    expect(await piani.elencoObiettivi(), isEmpty);
  });
  test('spese previste una volta sola e quanto mettere da parte per le spese annuali', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    final risparmi = await archivio.creaConto(
      spaceId: personale,
      nome: 'Risparmi',
      tipo: 'corrente',
      saldoInizialeCent: 5000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    final oggi = DateTime(2026, 12, 8);
    final scadenze = ArchivioScadenze(db, utenteId: () => utente, oggi: () => oggi);
    final giorno = DateTime(2027, 6, 8);
    await scadenze.salva(
      spaceId: personale,
      tipo: 'altro',
      nome: 'Vacanza',
      importoCent: -120000,
      importoStimato: true,
      frequenza: Frequenza(UnitaFrequenza.anno, giorno: giorno.day, mese: giorno.month),
      inizio: giorno,
      fine: giorno,
      accountId: conto,
    );
    await scadenze.salva(
      spaceId: personale,
      tipo: 'tassa',
      nome: 'Bollo',
      importoCent: -24000,
      importoStimato: false,
      frequenza: Frequenza.annuale,
      inizio: DateTime(2027, 7, 1),
      accountId: conto,
    );
    await scadenze.salva(
      spaceId: personale,
      tipo: 'abbonamento',
      nome: 'Streaming',
      importoCent: -1299,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: conto,
    );
    final elenco = await scadenze.elenco();
    final vacanza = elenco.firstWhere((s) => s.nome == 'Vacanza');
    expect(vacanza.unaTantum, isTrue);
    expect(vacanza.fine, giorno);
    expect(vacanza.mensileCent, 0);
    expect(vacanza.descrizioneFrequenza, 'Una volta sola: 8 giugno 2027');
    expect(vacanza.stato.prossima, giorno);
    expect(vacanza.creata, isNotNull);
    expect(elenco.firstWhere((s) => s.nome == 'Bollo').unaTantum, isFalse);
    expect(elenco.firstWhere((s) => s.nome == 'Bollo').mensileCent, -2000);

    // non e' un abbonamento ne' una spesa fissa
    final controllo = await archivio.controlloAbbonamenti(oggi: () => oggi).first;
    expect(controllo.fisse.map((v) => v.nome), isNot(contains('Vacanza')));
    expect(controllo.abbonamenti.map((v) => v.nome), isNot(contains('Vacanza')));

    // tornare a una scadenza ricorrente toglie la fine
    final (_, _) = await scadenze.salva(
      id: vacanza.id,
      spaceId: personale,
      tipo: 'altro',
      nome: 'Vacanza',
      importoCent: -120000,
      importoStimato: true,
      frequenza: Frequenza.annuale,
      inizio: giorno,
      accountId: conto,
    );
    expect((await scadenze.elenco()).firstWhere((s) => s.nome == 'Vacanza').unaTantum, isFalse);
    await scadenze.salva(
      id: vacanza.id,
      spaceId: personale,
      tipo: 'altro',
      nome: 'Vacanza',
      importoCent: -120000,
      importoStimato: true,
      frequenza: Frequenza.annuale,
      inizio: giorno,
      fine: giorno,
      accountId: conto,
    );

    final accantonamenti = ArchivioAccantonamenti(archivio, oggi: () => oggi);
    final a = accantonamenti.calcola(await scadenze.elenco());
    expect(a.voci.map((v) => v.spesa.nome), ['Vacanza', 'Bollo']);
    expect(a.voci.first.quotaMensileCent, 20000); // 6 mesi
    expect(a.voci.first.daAvereCent, 0);
    expect(a.voci.last.quotaMensileCent, 2000);
    // dal 1 luglio all'8 dicembre: 160 giorni su 365
    expect(a.voci.last.daAvereCent, (24000 * 160 / 365).round());
    expect(a.mensileCent, 22000);
    expect(a.mancanteCent(5000), a.daAvereCent - 5000);

    expect(await accantonamenti.conto(), isNull);
    await accantonamenti.scegliConto(risparmi);
    expect(await accantonamenti.conto(), risparmi);
    await accantonamenti.scegliConto(null);
    expect(await accantonamenti.conto(), isNull);
  });

  test('tredicesima: proposta dallo stipendio di dicembre e riconosciuta nello stesso bonifico', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    final scadenze = ArchivioScadenze(db, utenteId: () => utente, oggi: () => DateTime(2026, 12, 9));
    final stipendi = [
      for (var m = 0; m < 12; m++)
        await archivio.creaMovimento(
          accountId: conto,
          entrata: true,
          // dicembre 2025: stipendio piu' tredicesima nello stesso bonifico
          importoCent: m == 0 ? 350000 : 180000,
          data: DateTime(2025, 12 + m, m == 0 ? 18 : 27),
          descrizione: 'AZIENDA ESEMPIO SPA STIPENDIO',
        ),
    ];
    final (idStipendio, _) = await scadenze.salva(
      spaceId: personale,
      tipo: 'stipendio',
      nome: 'Stipendio',
      importoCent: 180000,
      importoStimato: false,
      frequenza: const Frequenza(UnitaFrequenza.mese, giorno: 27),
      inizio: DateTime(2025, 12, 27),
      accountId: conto,
      testo: 'azienda esempio spa stipendio',
      movimentiDaCollegare: stipendi,
    );
    final proposte = await scadenze.proposteMensilita();
    expect(proposte, hasLength(1));
    final t = proposte.single;
    expect(t.stipendioId, idStipendio);
    expect(t.mensilita.tipo, MensilitaExtra.tredicesima);
    expect(t.mensilita.insiemeAlloStipendio, isTrue);
    expect(t.mensilita.importoCent, 170000);
    expect(t.proposta.prossima, DateTime(2026, 12, 18));
    expect(t.proposta.testo, isNot(contains('stipendio')));

    await scadenze.salva(
      spaceId: personale,
      tipo: 'stipendio',
      nome: t.proposta.nome,
      importoCent: t.proposta.importoCent,
      importoStimato: true,
      frequenza: const Frequenza(UnitaFrequenza.anno),
      inizio: DateTime(2025, 12, 18),
      accountId: conto,
      testo: t.proposta.testo,
    );
    expect(await scadenze.proposteMensilita(), isEmpty);
    final elenco = await scadenze.elenco();
    final tredicesima = elenco.firstWhere((s) => s.nome == 'Tredicesima');
    // pagata dentro il bonifico di dicembre 2025: non e' in ritardo
    expect(tredicesima.pagamenti, [DateTime(2025, 12, 18)]);
    expect(tredicesima.importiPagati, [(DateTime(2025, 12, 18), 170000)]);
    expect(tredicesima.stato.prossima, DateTime(2026, 12, 18));
    final stipendio = elenco.firstWhere((s) => s.id == idStipendio);
    expect(stipendio.importiPagati.first, (DateTime(2025, 12, 18), 180000));

    // "Non ce l'ho": la quattordicesima non e' proposta, la tredicesima scartata non torna
    await scadenze.scartaMensilita(idStipendio, MensilitaExtra.tredicesima);
  });

  test('viaggi: etichetta, spese di piu\' spazi, valuta, riepilogo e avvisi del budget', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final comune = await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    final viaggi = ArchivioViaggi(archivio, oggi: () => DateTime(2027, 3, 12));
    final id = await viaggi.crea(
      spaceId: coppia,
      nome: 'Londra',
      dal: DateTime(2027, 3, 10),
      al: DateTime(2027, 3, 14),
      budgetCent: 100000,
      valuta: 'GBP',
      cambio: 0.85,
    );
    expect(
      () => viaggi.crea(spaceId: coppia, nome: 'X', dal: DateTime(2027, 3, 10), al: DateTime(2027, 3, 1)),
      throwsArgumentError,
    );
    var v = (await viaggi.elenco()).single;
    expect(v.id, id);
    expect(v.cambio, 0.85);
    expect((await archivio.etichette.elenco(spaceId: coppia).first).map((e) => e.nome), ['Londra']);

    final volo = await archivio.creaMovimento(
      accountId: comune,
      entrata: false,
      importoCent: 30000,
      data: DateTime(2027, 3, 10),
      descrizione: 'Volo',
    );
    final pub = await archivio.creaMovimento(
      accountId: mio,
      entrata: false,
      importoCent: 4000,
      data: DateTime(2027, 3, 11),
      descrizione: 'Pub',
    );
    await archivio.creaMovimento(
      accountId: mio,
      entrata: false,
      importoCent: 999,
      data: DateTime(2027, 4, 1),
      descrizione: 'Fuori periodo',
    );
    expect([for (final m in await viaggi.daAggiungere(v).first) m.descrizione], ['Volo', 'Pub']);
    await viaggi.aggiungiMovimento(v, transactionId: volo, spaceId: coppia);
    await viaggi.aggiungiMovimento(v, transactionId: pub, spaceId: personale);
    expect(await viaggi.daAggiungere(v).first, isEmpty);

    // 42,50 sterline in contanti = 50 euro
    final taxi = await viaggi.nuovaSpesa(
      v,
      accountId: mio,
      importoCent: 4250,
      inValuta: true,
      data: DateTime(2027, 3, 12),
      descrizione: 'Taxi',
    );
    final riga = await db.get('SELECT importo_cent, note FROM transactions WHERE id = ?', [taxi]);
    expect(riga['importo_cent'], -5000);
    expect(riga['note'], 'Pagato 42,50 GBP (1 € = 0,85 GBP)');

    var r = await viaggi.riepilogo(v);
    expect(r.totaleCent, 39000);
    expect(r.spese.map((s) => s.descrizione), ['Taxi', 'Pub', 'Volo']);
    expect(r.restanteCent, 61000);
    expect(avvisiViaggi([r]), isEmpty);

    await viaggi.togliMovimento(v, pub);
    r = await viaggi.riepilogo(v);
    expect(r.totaleCent, 35000);

    // rinominando il viaggio cambia anche l'etichetta e le spese restano
    await viaggi.modifica(v, nome: 'Londra 2027', dal: v.dal, al: v.al, budgetCent: 40000, valuta: 'GBP', cambio: 0.85);
    v = (await viaggi.elenco()).single;
    expect(v.nome, 'Londra 2027');
    r = await viaggi.riepilogo(v);
    expect(r.totaleCent, 35000);
    expect(avvisiViaggi([r]).single.chiave, 'viaggio:$id:80');

    final avvisi = ArchivioAvvisi(archivio, oggi: () => DateTime(2027, 3, 12, 9));
    expect((await avvisi.viaggiDaControllare()).single.viaggio.id, id);

    await viaggi.elimina(id);
    expect(await viaggi.elenco(), isEmpty);
  });

  test('garanzie: proposte dagli acquisti durevoli, scadenza e avviso', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    for (final (chiave, parent, livello) in [
      ('spesa.casa', null, 1),
      ('spesa.casa.arredamento', 'spesa.casa', 2),
      ('spesa.casa.arredamento.elettrodomestici', 'spesa.casa.arredamento', 3),
      ('spesa.alimentari', null, 1),
      ('spesa.alimentari.spesa', 'spesa.alimentari', 2),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave],
      );
    }
    final lavatrice = await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 39900,
      data: DateTime(2024, 12, 20),
      descrizione: 'Negozio Esempio',
      categoryId: idCategoria('spesa.casa.arredamento.elettrodomestici'),
    );
    final frullatore = await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 4900,
      data: DateTime(2026, 11, 2),
      descrizione: 'Casalinghi',
      categoryId: idCategoria('spesa.casa.arredamento.elettrodomestici'),
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 9000,
      data: DateTime(2026, 11, 3),
      descrizione: 'Supermercato',
      categoryId: idCategoria('spesa.alimentari.spesa'),
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 50000,
      data: DateTime(2024, 1, 3),
      descrizione: 'Troppo vecchio',
      categoryId: idCategoria('spesa.casa.arredamento.elettrodomestici'),
    );

    final garanzie = ArchivioGaranzie(archivio, oggi: () => DateTime(2026, 12, 8));
    Future<List<String>> proposte() async => [for (final a in await garanzie.proposte().first) a.transactionId];
    expect(await proposte(), [frullatore, lavatrice]);

    await garanzie.aggiungi(
      spaceId: personale,
      prodotto: 'Lavatrice',
      negozio: 'Negozio Esempio',
      dataAcquisto: DateTime(2024, 12, 20),
      scadenza: scadenzaGaranzia(DateTime(2024, 12, 20)),
      transactionId: lavatrice,
    );
    await garanzie.scarta(frullatore);
    expect(await proposte(), isEmpty);
    expect(
      () => garanzie.aggiungi(
        spaceId: personale,
        prodotto: 'X',
        dataAcquisto: DateTime(2026, 2, 1),
        scadenza: DateTime(2026, 1, 1),
      ),
      throwsArgumentError,
    );

    final elenco = await garanzie.elenco();
    expect(elenco.single.scadenza, DateTime(2026, 12, 20));
    expect((await garanzie.diMovimento(lavatrice).first)?.prodotto, 'Lavatrice');
    expect((await garanzie.garanzie().first).single.stato(DateTime(2026, 12, 8)), StatoGaranzia.inScadenza);

    final canale = CanaleFinto(programmabile: false);
    final gestore = GestoreAvvisi(archivio, canale, pronto: () => true, oggi: () => DateTime(2026, 12, 8, 10));
    await gestore.controlla();
    final avvisi = await gestore.controlla();
    expect(avvisi.map((a) => a.titolo), contains('La garanzia di Lavatrice scade il 20/12/2026'));
    expect(await gestore.controlla(), isEmpty);

    await garanzie.modifica(
      elenco.single.id,
      prodotto: 'Lavatrice 8 kg',
      dataAcquisto: DateTime(2024, 12, 20),
      scadenza: DateTime(2027, 12, 20),
      negozio: 'Negozio Esempio',
    );
    expect((await garanzie.elenco()).single.prodotto, 'Lavatrice 8 kg');
    await garanzie.elimina(elenco.single.id);
    expect(await garanzie.elenco(), isEmpty);
  });

  test('piano di risparmio: entrate vere e attese, spese necessarie senza le annuali, gia\' messo da parte', () async {
    final spazio = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: spazio,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026, 6, 1),
    );
    final salvadanaio = await archivio.creaConto(
      spaceId: spazio,
      nome: 'Salvadanaio',
      tipo: 'salvadanaio',
      dataSaldoIniziale: DateTime(2026, 6, 1),
    );
    for (final (chiave, parent, livello, necessita) in [
      ('spesa.casa', null, 1, null),
      ('spesa.casa.abitazione', 'spesa.casa', 2, 'essenziale'),
      ('spesa.svago', null, 1, null),
      ('spesa.svago.uscite', 'spesa.svago', 2, 'discrezionale'),
      ('spesa.auto', null, 1, null),
      ('spesa.auto.assicurazione', 'spesa.auto', 2, 'importante'),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, necessita) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave, necessita],
      );
    }
    Future<String> movimento(DateTime data, int cent, {String? categoria}) => archivio.creaMovimento(
      accountId: conto,
      entrata: cent > 0,
      importoCent: cent.abs(),
      data: data,
      descrizione: 'prova',
      categoryId: categoria == null ? null : idCategoria(categoria),
    );
    String? assicurazione;
    for (var m = 6; m <= 12; m++) {
      await movimento(DateTime(2026, m, 1), 200000);
      await movimento(DateTime(2026, m, 3), -70000, categoria: 'spesa.casa.abitazione');
      if (m < 12) {
        await movimento(DateTime(2026, m, 10), -30000, categoria: 'spesa.svago.uscite');
        await movimento(DateTime(2026, m, 15), -5000); // senza categoria: conta come necessaria
      }
      if (m == 9) {
        assicurazione = await movimento(DateTime(2026, 9, 20), -60000, categoria: 'spesa.auto.assicurazione');
      }
    }
    // dicembre: tredicesima, una spesa per svago, 500 € nel salvadanaio
    await movimento(DateTime(2026, 12, 5), 150000);
    await movimento(DateTime(2026, 12, 6), -12000, categoria: 'spesa.svago.uscite');
    await archivio.creaTrasferimento(
      daContoId: conto,
      aContoId: salvadanaio,
      importoCent: 50000,
      data: DateTime(2026, 12, 2),
    );
    final scadenze = ArchivioScadenze(db, utenteId: () => utente, oggi: () => DateTime(2026, 12, 10));
    await scadenze.salva(
      spaceId: spazio,
      tipo: 'assicurazione',
      nome: 'Assicurazione auto',
      importoCent: -60000,
      importoStimato: false,
      frequenza: const Frequenza(UnitaFrequenza.anno, giorno: 20, mese: 9),
      inizio: DateTime(2026, 9, 20),
      accountId: conto,
      movimentiDaCollegare: [assicurazione!],
    );
    // un premio atteso a fine mese
    await scadenze.salva(
      spaceId: spazio,
      tipo: 'altro',
      nome: 'Premio',
      importoCent: 100000,
      importoStimato: false,
      frequenza: const Frequenza(UnitaFrequenza.mese),
      inizio: DateTime(2026, 12, 20),
      fine: DateTime(2026, 12, 20),
      accountId: conto,
    );
    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 10));
    final vacanza = await piani.salvaObiettivo(
      spaceId: spazio,
      nome: 'Vacanza',
      importoCent: 120000,
      scadenza: DateTime(2027, 6, 30),
    );
    await piani.versa(goalId: vacanza, spaceId: spazio, importoCent: 10000, data: DateTime(2026, 12, 8));

    final archivioPiano = ArchivioPianoRisparmio(archivio, oggi: () => DateTime(2026, 12, 10));
    final (d, sufficienti) = await archivioPiano.leggiDati();
    expect(sufficienti, isTrue);
    expect(d.entrateAbitualiCent, 200000);
    expect(d.entrateMeseCent, 200000 + 150000 + 100000); // arrivate + premio atteso
    expect(d.necessitaCent, 75000); // affitto e spese senza categoria, non l'assicurazione
    final acc = ArchivioAccantonamenti(archivio, oggi: () => DateTime(2026, 12, 10)).calcola(await scadenze.elenco());
    expect(acc.mensileCent, greaterThan(0));
    expect(d.accantonamentiCent, acc.mensileCent);
    // Revolut: 6 mesi da 950 €, meno l'assicurazione, piu' dicembre; salvadanaio 500 €
    expect(d.liquidiCent, 6 * 95000 - 60000 + (350000 - 70000 - 12000 - 50000) + 50000);
    expect(d.messoDaParteCent, 50000 + 10000);
    expect(d.desideriSpesiCent, 12000);
    expect(d.obiettivi.single.nome, 'Vacanza');
    expect(d.obiettivi.single.alMeseCent, (110000 / 7).ceil());
    expect(d.fondoComeObiettivo, isFalse);

    final tutti = await archivioPiano.calcola();
    expect(tutti.scelta, IntensitaRisparmio.forte);
    expect(tutti.piano.extraCent, 250000);
    expect(
      tutti.perIntensita[IntensitaRisparmio.forte]!.obiettivoCent,
      greaterThan(tutti.perIntensita[IntensitaRisparmio.equilibrato]!.obiettivoCent),
    );
    await archivioPiano.scegliIntensita(IntensitaRisparmio.equilibrato);
    expect((await archivioPiano.calcola()).scelta, IntensitaRisparmio.equilibrato);

    // stipendio arrivato il primo del mese: a 9 giorni il piano e' ancora indietro
    final conStipendio = await archivioPiano.calcola();
    expect(conStipendio.stipendioIl, DateTime(2026, 12, 1));
    expect((await archivioPiano.avvisi()).single.chiave, 'risparmi:2026-12:promemoria');
    expect(await archivioPiano.contiDallaBanca(), isEmpty);

    // un obiettivo per il fondo emergenza sostituisce la quota del fondo
    await piani.salvaObiettivo(spaceId: spazio, nome: 'Fondo emergenze', importoCent: 500000);
    expect((await archivioPiano.leggiDati()).$1.fondoComeObiettivo, isTrue);
  });

  test(
    'piano di risparmio: primo mese a meta\' escluso, entrate scritte a mano, viaggi tra le spese previste',
    () async {
      final spazio = await spazioPersonale();
      final conto = await archivio.creaConto(
        spaceId: spazio,
        nome: 'Revolut',
        tipo: 'corrente',
        saldoInizialeCent: 300000,
        dataSaldoIniziale: DateTime(2026, 9, 15),
      );
      Future<String> movimento(DateTime data, int cent) => archivio.creaMovimento(
        accountId: conto,
        entrata: cent > 0,
        importoCent: cent.abs(),
        data: data,
        descrizione: 'prova',
      );
      // banca collegata dal 15 settembre: settembre ha solo una parte delle entrate
      await movimento(DateTime(2026, 9, 15), 50000);
      await movimento(DateTime(2026, 10, 27), 180000);
      await movimento(DateTime(2026, 11, 27), 260000);
      await movimento(DateTime(2026, 11, 28), -20000);
      final oggi = DateTime(2026, 12, 10);
      final archivioPiano = ArchivioPianoRisparmio(archivio, oggi: () => oggi);

      // con meno di 6 mesi la media dei mesi interi (settembre no)
      expect((await archivioPiano.leggiDati()).$1.entrateAbitualiCent, (180000 + 260000) ~/ 2);
      expect((await archivioPiano.calcola()).abitualiManuali, isFalse);

      // scritte a mano
      await archivioPiano.scriviEntrateAbituali(200000);
      expect(await archivioPiano.entrateAbitualiScritte(), 200000);
      expect((await archivioPiano.leggiDati()).$1.entrateAbitualiCent, 200000);
      expect((await archivioPiano.calcola()).abitualiManuali, isTrue);
      await archivioPiano.scriviEntrateAbituali(null);
      expect(await archivioPiano.entrateAbitualiScritte(), isNull);
      expect((await archivioPiano.leggiDati()).$1.entrateAbitualiCent, (180000 + 260000) ~/ 2);

      // un viaggio con budget: quanto resta conta come spesa prevista il giorno della partenza
      final viaggi = ArchivioViaggi(archivio, oggi: () => oggi);
      final firenze = await viaggi.crea(
        spaceId: spazio,
        nome: 'Firenze',
        dal: DateTime(2026, 12, 19),
        al: DateTime(2026, 12, 21),
        budgetCent: 60000,
      );
      await viaggi.crea(spaceId: spazio, nome: 'Senza budget', dal: DateTime(2027, 1, 5), al: DateTime(2027, 1, 6));
      await viaggi.crea(
        spaceId: spazio,
        nome: 'Gia\' fatto',
        dal: DateTime(2026, 11, 1),
        al: DateTime(2026, 11, 3),
        budgetCent: 50000,
      );
      final albergo = await movimento(DateTime(2026, 12, 5), -15000);
      final v = (await viaggi.elenco()).firstWhere((v) => v.id == firenze);
      await viaggi.aggiungiMovimento(v, transactionId: albergo, spaceId: spazio);
      final previsto = (await viaggi.previsti()).single;
      expect(previsto.nome, 'Viaggio: Firenze');
      expect(previsto.restanteCent, 45000);
      expect(previsto.giorno, DateTime(2026, 12, 19));

      final scadenze = await ArchivioScadenze(db, utenteId: () => utente, oggi: () => oggi).elenco();
      final acc = ArchivioAccantonamenti(archivio, oggi: () => oggi).calcola(scadenze, viaggi: await viaggi.previsti());
      expect(acc.voci.single.spesa.nome, 'Viaggio: Firenze');
      expect(acc.mensileCent, 45000);
      expect((await archivioPiano.leggiDati()).$1.accantonamentiCent, 45000);

      final previsione = (await ArchivioPrevisione(
        archivio,
        orologio: () => DateTime(2026, 12, 10, 10),
      ).calcola()).first.previsione;
      final voce = previsione.voci.singleWhere((v) => v.nome == 'Viaggio: Firenze');
      expect(voce.importoCent, -45000);
      expect(voce.data, DateTime(2026, 12, 19));
    },
  );

  test('acquisti a rate: proposti dai movimenti, salvati con la fine, contati tra le rate e i debiti', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    Future<String> uscita(DateTime data, int cent, String descrizione) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: data,
      descrizione: descrizione,
    );
    for (final mese in [9, 10, 11]) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(2026, mese, 27),
        descrizione: 'Stipendio',
      );
      await uscita(DateTime(2026, mese, 3), 50000, 'Spese');
    }
    final k1 = await uscita(DateTime(2026, 10, 5), 4990, 'Klarna*ZALANDO');
    final k2 = await uscita(DateTime(2026, 11, 4), 4990, 'Klarna*ZALANDO');
    await uscita(DateTime(2026, 11, 8), 2500, 'Klarna*IKEA'); // un pagamento solo non basta
    await uscita(DateTime(2026, 11, 10), 999, 'PayPal *Spotify');
    final rate = ArchivioRate(archivio, oggi: () => DateTime(2026, 11, 20));
    final proposte = await rate.proposte();
    expect(proposte, hasLength(1));
    final p = proposte.single;
    expect(p.fornitore.nome, 'Klarna');
    expect(p.rataCent, 4990);
    expect(p.pagate, 2);
    expect(p.movimenti, [k1, k2]);
    expect(p.spaceId, personale);
    expect(p.accountId, conto);
    // le rate Klarna non vengono proposte anche come abbonamento
    final scadenze = ArchivioScadenze(db, utenteId: () => archivio.utenteId(), oggi: () => DateTime(2026, 11, 20));
    expect((await scadenze.proposte()).map((x) => x.nome), isNot(contains('Klarna*ZALANDO')));

    final id = await rate.salvaProposta(p);
    final s = (await archivio.scadenze.elenco()).singleWhere((x) => x.id == id);
    expect(s.tipo, 'rata');
    expect(s.nome, 'Klarna · 3 rate');
    expect(s.importoCent, -4990);
    expect(s.inizio, DateTime(2026, 10, 5));
    expect(s.fine, DateTime(2026, 12, 5));
    expect(s.pagamenti, hasLength(2));
    expect(s.note, contains('3 rate da 49,90 €'));
    // i movimenti sono collegati: niente piu' proposte
    expect(await rate.proposte(), isEmpty);
    final quadro = await rate.inCorso();
    expect(quadro.piani.map((x) => x.id), [id]);
    expect(quadro.residuoCent, 4990);
    expect(quadro.rateRimanenti, 1);
    expect(quadro.ultimaRata, DateTime(2026, 12, 5));
    // la rata che resta e' un debito per la salute
    final salute = await ArchivioConsigli(archivio, oggi: () => DateTime(2026, 11, 20)).salute();
    expect(salute.indicatori.singleWhere((i) => i.chiave == 'debiti').valore, '49,90 €');
    // finito il piano, sparisce dal quadro
    expect((await ArchivioRate(archivio, oggi: () => DateTime(2026, 12, 6)).inCorso()).piani, isEmpty);

    // a mano da un movimento: l'IKEA e' la seconda di quattro rate
    final ikea = (await archivio.movimenti().first).singleWhere((m) => m.descrizione == 'Klarna*IKEA');
    final id2 = await rate.creaDaMovimento(ikea, totale: 4, numero: 2);
    final s2 = (await archivio.scadenze.elenco()).singleWhere((x) => x.id == id2);
    expect(s2.nome, 'Klarna · 4 rate');
    expect(s2.inizio, DateTime(2026, 10, 8));
    expect(s2.fine, DateTime(2027, 1, 8));
    expect(s2.pagamenti, [DateTime(2026, 11, 8)]);
    final quadro2 = await rate.inCorso();
    expect(quadro2.piani.map((x) => x.id), [id, id2]);
    expect(quadro2.residuoCent, 4990 + 2 * 2500);
  });

  test('budget: dove vanno le entrate di un mese normale e spese senza limite', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 200000,
      dataSaldoIniziale: DateTime(2026, 6, 1),
    );
    for (var m = 6; m <= 11; m++) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(2026, m, 27),
        descrizione: 'Stipendio',
      );
    }
    for (final (chiave, parent, livello) in [
      ('spesa.casa', null, 1),
      ('spesa.casa.abitazione', 'spesa.casa', 2),
      ('spesa.casa.abitazione.affitto', 'spesa.casa.abitazione', 3),
      ('spesa.svago', null, 1),
      ('spesa.svago.ristoranti', 'spesa.svago', 2),
      ('spesa.svago.shopping', 'spesa.svago', 2),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave],
      );
    }
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -70000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 1),
      accountId: conto,
      categoryId: idCategoria('spesa.casa.abitazione.affitto'),
    );
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'abbonamento',
      nome: 'Netflix',
      importoCent: -1299,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 5),
      accountId: conto,
    );
    Future<void> uscita(DateTime data, int cent, String chiave) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: data,
      descrizione: chiave,
      categoryId: idCategoria(chiave),
    );
    await uscita(DateTime(2026, 12, 2), 15000, 'spesa.svago.shopping');
    await uscita(DateTime(2026, 12, 4), 8000, 'spesa.svago.ristoranti');
    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 10));
    await piani.impostaLimite(
      spaceId: personale,
      categoryId: idCategoria('spesa.svago.ristoranti'),
      importoCent: 30000,
    );
    // 1.200 € entro fine novembre 2027: 100 € al mese
    await piani.salvaObiettivo(
      spaceId: personale,
      nome: 'Vacanza',
      importoCent: 120000,
      scadenza: DateTime(2027, 11, 30),
    );

    final a = await piani.assegnazione(personale);
    expect(a.mese.entrateCent, 200000);
    expect(a.fisse.map((s) => s.nome), unorderedEquals(['Affitto', 'Netflix']));
    expect(a.mese.fisseCent, 71299);
    expect(a.mese.limitiCent, 30000);
    expect(a.obiettiviCent, 10000);
    expect(a.viaggiCent, 0);
    expect(a.mese.accantonamentiCent, 10000);
    expect(a.mese.nonAssegnatoCent, 200000 - 71299 - 30000 - 10000);
    expect(a.mese.inEccesso, isFalse);
    expect(a.riportoCent, 0);
    final senza = await piani.senzaLimite(personale);
    expect(senza.map((x) => (x.$1.chiave, x.$2)), [('spesa.svago.shopping', 15000)]);

    // con un limite su tutta la casa l'affitto sta nel limite, non tra le fisse
    await piani.impostaLimite(spaceId: personale, categoryId: idCategoria('spesa.casa'), importoCent: 80000);
    final b = await piani.assegnazione(personale);
    expect(b.fisse.map((s) => s.nome), ['Netflix']);
    expect(b.mese.fisseCent, 1299);
    expect(b.mese.limitiCent, 110000);
    // assegnato piu' di quanto entra
    await piani.impostaLimite(spaceId: personale, categoryId: idCategoria('spesa.svago.shopping'), importoCent: 100000);
    expect((await piani.assegnazione(personale)).mese.inEccesso, isTrue);
    expect(await piani.senzaLimite(personale), isEmpty);
  });
}
