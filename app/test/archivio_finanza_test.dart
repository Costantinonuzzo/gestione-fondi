import 'aiuti/tutto_archivio.dart';

void main() {
  preparaBanco();

  test('grafici: spese per categoria del mese e andamento di 12 mesi', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    final r = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: conto},
      nomeFile: 'estratto.csv',
    );
    expect(r.importati, 12);

    final spese = await archivio.spesePerCategoria(DateTime(2026, 11)).first;
    final totale = spese.values.fold<int>(0, (t, v) => t + v);
    final mese = await archivio.totaliMese(DateTime(2026, 11)).first;
    expect(totale, mese.usciteCent); // le barre sommano alle uscite del mese
    expect(spese[idCategoria(CategoriePredefinite.canoneConto)], 999);
    expect(await archivio.spesePerCategoria(DateTime(2026, 10)).first, isEmpty);

    final andamento = await archivio.andamento(oggi: DateTime(2026, 12, 8)).first;
    expect(andamento, hasLength(12));
    expect(andamento.first.$1, DateTime(2026, 1));
    expect(andamento.last.$1, DateTime(2026, 12));
    final novembre = andamento.firstWhere((x) => x.$1 == DateTime(2026, 11)).$2;
    expect(novembre.entrateCent, 180000);
    expect(novembre.usciteCent, mese.usciteCent);
    expect(andamento.where((x) => x.$1 != DateTime(2026, 11)).every((x) => x.$2.entrateCent == 0), isTrue);
  });

  test('resoconto Excel: stessi totali del cruscotto, filtro per spazio', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: conto},
      nomeFile: 'estratto.csv',
    );
    final (da, a) = periodoResoconto(1, oggi: DateTime(2026, 12, 8), meseInCorso: false);
    final spazi = await archivio.spazi().first;
    final r = await archivio.resoconto(da: da, a: a, spazio: spazi.firstWhere((s) => s.id == personale));
    final mese = await archivio.totaliMese(DateTime(2026, 11)).first;
    expect(r.mesi, [DateTime(2026, 11)]);
    expect(r.totale.entrate, mese.entrateCent);
    expect(r.totale.uscite, mese.usciteCent);
    expect(r.righe.map((x) => x.conto).toSet(), {'Revolut personale'});
    expect(r.righe.where((x) => x.tipo == 'giroconto'), isNotEmpty);

    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final soloCoppia = await archivio.resoconto(
      da: da,
      a: a,
      spazio: (await archivio.spazi().first).firstWhere((s) => s.id == coppia),
    );
    expect(soloCoppia.righe, isEmpty);
    final tutti = await archivio.resoconto(da: da, a: a);
    expect(tutti.righe, hasLength(r.righe.length));
    expect(tutti.spazio, 'Tutti gli spazi');
    expect(creaResocontoXlsx(tutti).length, greaterThan(1000));
  });

  test('stagionalita: mesi cari dagli anni passati, consiglio del mese e previsione corretta', () async {
    final spazio = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: spazio,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2024, 12, 1),
    );
    for (final (chiave, parent, livello) in [
      ('spesa.casa', null, 1),
      ('spesa.casa.utenze', 'spesa.casa', 2),
      ('spesa.svago', null, 1),
      ('spesa.svago.regali', 'spesa.svago', 2),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          'spesa',
          chiave.split('.').last,
          chiave,
        ],
      );
    }
    var n = 0;
    Future<void> movimento(String data, int cent, String? categoria, {String tipo = 'uscita'}) async {
      final id = 'stag${n++}';
      await db.execute(
        'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, descrizione) '
        "VALUES (?, ?, ?, ?, 'registrato', ?, ?, 'prova')",
        [id, spazio, conto, tipo, data, cent],
      );
      await db.execute(
        'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) '
        'VALUES (?, ?, ?, ?, ?)',
        ['s$id', spazio, id, categoria == null ? null : idCategoria(categoria), cent],
      );
    }

    // due anni interi, da dicembre 2024 a novembre 2026: 1.000 € al mese, a dicembre 500 € di regali in piu'
    for (var i = 0; i < 24; i++) {
      final m = DateTime(2024, 12 + i);
      final mese = '${m.year}-${m.month.toString().padLeft(2, '0')}';
      await movimento('$mese-02', 200000, null, tipo: 'entrata');
      await movimento('$mese-05', -100000, 'spesa.casa.utenze');
      if (m.month == 12) await movimento('$mese-20', -50000, 'spesa.svago.regali');
    }
    await movimento('2026-12-03', -3000, 'spesa.svago.regali'); // mese in corso: non conta

    final stagionalita = ArchivioStagionalita(archivio, oggi: () => DateTime(2026, 12, 8));
    final s = (await stagionalita.calcola())!;
    expect(s.mesiOsservati, 24);
    expect(s.mediaMensileCent, 104167);
    final dicembre = s.perMese(12);
    expect(dicembre.mediaCent, 150000);
    expect(dicembre.caro, isTrue);
    expect(dicembre.categorie.map((c) => c.id), [idCategoria('spesa.svago.regali')]);
    expect(s.perMese(5).caro, isFalse);
    expect(s.cari.map((m) => m.mese), [12]);
    expect((await stagionalita.nomiCategorie())[idCategoria('spesa.svago.regali')], 'svago › regali');
    // solo i conti di coppia: nessun movimento, niente stagionalita'
    expect(await stagionalita.calcola(tipoSpazio: 'condiviso'), isNull);

    // il consiglio del mese caro, con la categoria che lo spiega
    final consigli = ArchivioConsigli(archivio, oggi: () => DateTime(2026, 12, 8));
    final dati = await consigli.leggiDati();
    expect(dati.stagionalita?.perMese(12).extraCent, 45833);
    final avviso = (await consigli.calcola()).firstWhere((c) => c.tipo == 'stagionalita');
    expect(avviso.chiave, 'stagionalita:2026-12');
    expect(avviso.titolo, 'Questo mese di solito spendi 458,33 € in più');
    expect(avviso.testo, contains('in media 1.500,00 €, contro 1.041,67 € di un mese normale'));
    expect(avviso.testo, contains('soprattutto svago › regali (+458,33 €)'));
    expect(avviso.importoCent, 45833);
    // dal 15 novembre si avvisa del dicembre in arrivo
    final prima = (await ArchivioConsigli(
      archivio,
      oggi: () => DateTime(2026, 11, 20),
    ).calcola()).where((c) => c.tipo == 'stagionalita').toList();
    expect(prima.map((c) => c.chiave), ['stagionalita:2026-12']);
    expect(prima.single.titolo, 'A dicembre di solito spendi 456,52 € in più'); // senza novembre: 23 mesi
    expect(
      (await ArchivioConsigli(
        archivio,
        oggi: () => DateTime(2026, 11, 10),
      ).calcola()).where((c) => c.tipo == 'stagionalita'),
      isEmpty,
    );

    // la previsione di dicembre alza la media recente (settembre-novembre normali)
    final previsione = (await ArchivioPrevisione(
      archivio,
      orologio: () => DateTime(2026, 12, 8, 10),
    ).calcola()).first.previsione;
    expect(previsione.spesaGiornalieraCent, isNotNull);
    expect(previsione.fattoreStagionale, closeTo(1.5, 0.05));
    expect(previsione.conStagione, isTrue);
    expect(
      previsione.spesaGiornalieraStagionaleCent,
      (previsione.spesaGiornalieraCent! * previsione.fattoreStagionale).round(),
    );
  });
  test('consigli: dati dal database, spese essenziali e detraibili, nascondere', () async {
    final spazio = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: spazio,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 1, 1),
    );
    for (final (chiave, parent, livello, necessita, rif) in [
      ('spesa.casa', null, 1, null, null),
      ('spesa.casa.utenze', 'spesa.casa', 2, 'essenziale', null),
      ('spesa.casa.utenze.luce', 'spesa.casa.utenze', 3, 'essenziale', null),
      ('spesa.salute', null, 1, null, null),
      ('spesa.salute.farmacia', 'spesa.salute', 2, 'essenziale', null),
      ('spesa.salute.farmacia.farmaci', 'spesa.salute.farmacia', 3, 'essenziale', 'Spese sanitarie'),
      ('spesa.svago', null, 1, null, null),
      ('spesa.svago.uscite', 'spesa.svago', 2, 'discrezionale', null),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, necessita, rif_730) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          'spesa',
          chiave.split('.').last,
          chiave,
          necessita,
          rif,
        ],
      );
    }
    var n = 0;
    Future<void> movimento(String data, int cent, String? categoria, {String tipo = 'uscita'}) async {
      final id = 'mov${n++}';
      await db.execute(
        'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, descrizione) '
        "VALUES (?, ?, ?, ?, 'registrato', ?, ?, 'prova')",
        [id, spazio, conto, tipo, data, cent],
      );
      await db.execute(
        'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) '
        'VALUES (?, ?, ?, ?, ?)',
        ['s$id', spazio, id, categoria == null ? null : idCategoria(categoria), cent],
      );
    }

    for (final m in ['09', '10', '11']) {
      await movimento('2026-$m-01', 200000, null, tipo: 'entrata');
      await movimento('2026-$m-05', -8000, 'spesa.casa.utenze.luce');
      await movimento('2026-$m-10', -2000, 'spesa.salute.farmacia.farmaci');
      await movimento('2026-$m-20', m == '11' ? -30000 : -10000, 'spesa.svago.uscite');
    }
    await movimento('2026-12-03', -5000, 'spesa.svago.uscite'); // mese in corso: non conta

    final consigli = ArchivioConsigli(archivio, oggi: () => DateTime(2026, 12, 8));
    final dati = await consigli.leggiDati();
    expect(dati.mesi.map((m) => m.mese.month), [6, 7, 8, 9, 10, 11]);
    final novembre = dati.mesi.last;
    expect(novembre.entrateCent, 200000);
    expect(novembre.usciteCent, 40000);
    expect(novembre.essenzialiCent, 10000);
    expect(novembre.perCategoria[idCategoria('spesa.svago.uscite')], 30000);
    expect(novembre.perCategoria[idCategoria('spesa.casa.utenze')], 8000);
    expect(dati.nomiCategorie[idCategoria('spesa.svago.uscite')], 'svago › uscite');
    expect(dati.annoDetraibili, 2026);
    expect(dati.detraibili, {'Spese sanitarie': 6000});
    // saldo 1.000 + 3 x 2.000 - 3 x 200 - 100 (ottobre e settembre) ... come nella lista conti
    final saldo = (await archivio.conti().first).single.saldoCent;
    expect(dati.saldoCorrentiCent, saldo);

    var elenco = await consigli.calcola();
    final crescita = elenco.firstWhere((c) => c.tipo == 'categoria_in_crescita');
    expect(crescita.titolo, 'svago › uscite: +200% a novembre 2026');
    expect(elenco.map((c) => c.tipo), contains('spese_730'));

    await consigli.nascondi(crescita);
    elenco = await consigli.calcola();
    expect(elenco.where((c) => c.tipo == 'categoria_in_crescita'), isEmpty);
    expect(await consigli.contaNascosti(), 1);
    final riga = await db.get('SELECT tipo, periodo, stato, dati FROM insights');
    expect(riga['periodo'], '2026-11-01');
    expect(valoriPerServer('insights', {'dati': riga['dati']})['dati'], isA<Map<String, dynamic>>());

    await consigli.ripristina(crescita);
    expect((await consigli.calcola()).where((c) => c.tipo == 'categoria_in_crescita'), hasLength(1));
    await consigli.nascondi(crescita);
    await consigli.ripristinaNascosti();
    expect(await consigli.contaNascosti(), 0);
  });
  test('patrimonio: uguale alla somma dei conti, giorno per giorno dall\'estratto', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    await archivio.creaConto(
      spaceId: coppia,
      nome: 'Revolut cointestato',
      tipo: 'corrente',
      saldoInizialeCent: 30000,
      dataSaldoIniziale: DateTime(2026, 12, 1),
    );
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    final salvadanaio = await archivio.creaConto(spaceId: personale, nome: 'Salvadanaio', tipo: 'salvadanaio');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio, ProdottoRevolut.risparmi: salvadanaio},
      nomeFile: 'estratto.csv',
    );
    final conti = await archivio.conti().first;
    final somma = conti.fold<int>(0, (t, c) => t + c.saldoCent);

    final a = await archivio.patrimonio.calcola(dal: DateTime(2026, 10, 1), al: DateTime(2026, 12, 8));
    expect(a.attuale, somma);
    expect(a.conti, hasLength(3));
    expect(a.perConto[mio]!.last, conti.firstWhere((c) => c.id == mio).saldoCent);
    // prima dell'estratto il conto personale non ha saldo; il cointestato parte il primo dicembre
    expect(a.perConto[mio]!.first, isNull);
    expect(a.condiviso.last, 30000);
    expect(a.personale.last, somma - 30000);
    // ogni giorno: coppia + personale = totale
    for (var i = 0; i < a.giorni.length; i++) {
      if (a.totale[i] == null) continue;
      expect(a.condiviso[i]! + a.personale[i]!, a.totale[i]);
    }

    // si aggiorna con i movimenti nuovi
    final aggiornato = archivio.patrimonio.andamento(dal: DateTime(2026, 12, 1), al: DateTime(2026, 12, 8));
    expect((await aggiornato.first).attuale, somma);
  });

  test('previsione di fine mese: per spazio, scadenze, spese variabili', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final comune = await archivio.creaConto(
      spaceId: coppia,
      nome: 'Cointestato',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    await archivio.creaConto(
      spaceId: personale,
      nome: 'Personale',
      tipo: 'corrente',
      saldoInizialeCent: 30000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    // spese variabili nel cointestato: 90 euro dal 10 settembre (89 giorni) = circa 1 euro al giorno
    for (var i = 0; i < 9; i++) {
      await db.execute(
        "INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione) "
        "VALUES (?, ?, ?, ?, -1000, 'uscita', 'registrato', 'Spesa')",
        [
          'v$i',
          coppia,
          comune,
          '2026-${(9 + i ~/ 3).toString().padLeft(2, '0')}-${(10 + i).toString().padLeft(2, '0')}',
        ],
      );
    }
    await archivio.scadenze.salva(
      spaceId: coppia,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -70000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: comune,
    );
    final previsione = ArchivioPrevisione(archivio, orologio: () => DateTime(2026, 12, 8, 10));
    final elenco = await previsione.calcola();
    expect(elenco.map((p) => p.nome), ['Tutti i conti', 'Coppia', 'Personale']);
    final c = elenco[1].previsione;
    expect(c.saldoOggiCent, 91000);
    expect(c.voci.single.nome, 'Affitto');
    expect(c.spesaGiornalieraCent, -101);
    expect(c.saldoFinaleCent, 91000 - 70000 - 23 * 101);
    expect(elenco[2].previsione.saldoFinaleCent, 30000);
    expect(elenco[2].entrateFisse, isFalse);
    expect(elenco.first.previsione.saldoFinaleCent, c.saldoFinaleCent + 30000);
    // il grafico del mese: reale fino a oggi, previsto da oggi
    expect(elenco[1].realeMese[7], 91000);
    expect(elenco[1].realeMese[8], isNull);
    expect(elenco[1].previstoMese[6], isNull);
    expect(elenco[1].previstoMese.last, c.saldoFinaleCent);
  });

  test('beni e debiti: valore aggiornato senza spese né entrate, fuori dai soldi disponibili', () async {
    final spazio = await spazioPersonale();
    final partenza = DateTime(2026, 1, 1);
    await archivio.creaConto(
      spaceId: spazio,
      nome: 'Conto',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: partenza,
    );
    final auto = await archivio.creaConto(
      spaceId: spazio,
      nome: 'Auto',
      tipo: 'investimenti',
      saldoInizialeCent: 1500000,
      dataSaldoIniziale: partenza,
    );
    await archivio.creaConto(
      spaceId: spazio,
      nome: 'Mutuo',
      tipo: 'prestito',
      saldoInizialeCent: -12000000,
      dataSaldoIniziale: partenza,
    );

    final id = await archivio.aggiornaValore(auto, valoreCent: 1400000, data: DateTime(2026, 6, 1));
    expect(id, isNotNull);
    final movimento = await db.get(
      'SELECT tipo, importo_cent, descrizione, giroconto_id FROM transactions WHERE id = ?',
      [id],
    );
    expect(movimento['tipo'], 'giroconto');
    expect(movimento['importo_cent'], -100000);
    expect(movimento['descrizione'], descrizioneAggiornamentoValore);
    expect(movimento['giroconto_id'], isNull);
    expect(await archivio.aggiornaValore(auto, valoreCent: 1400000, data: DateTime(2026, 6, 2)), isNull);
    await expectLater(archivio.aggiornaValore(auto, valoreCent: 1, data: DateTime(2025, 12, 31)), throwsArgumentError);

    final tutto = await archivio.patrimonio.calcola(dal: DateTime(2026, 6, 1), al: DateTime(2026, 6, 2));
    expect(tutto.perGruppo(), {
      GruppoPatrimonio.liquidita: 100000,
      GruppoPatrimonio.investimenti: 1400000,
      GruppoPatrimonio.debiti: -12000000,
    });
    expect(tutto.attuale, 100000 + 1400000 - 12000000);
    final liquidi = await archivio.patrimonio.calcola(
      dal: DateTime(2026, 6, 1),
      al: DateTime(2026, 6, 2),
      soloLiquidi: true,
    );
    expect(liquidi.attuale, 100000);
    // non e' una spesa
    final analisi = await archivio.analisi(da: DateTime(2026, 6), a: DateTime(2026, 6)).first;
    final giugno = analisi.totali[chiaveMese(DateTime(2026, 6))];
    expect((giugno?.entrateCent ?? 0, giugno?.usciteCent ?? 0), (0, 0));
  });
  test('riepilogo della settimana: spese, settimana prima, categorie, budget, scadenze in arrivo', () async {
    await db.writeTransaction((tx) async {
      for (final (id, parent, livello, nome) in [
        ('c1', null, 1, 'Alimentari'),
        ('c1a', 'c1', 2, 'Supermercato'),
        ('c2', null, 1, 'Trasporti'),
      ]) {
        await tx.execute('INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, ?, ?, ?, ?)', [
          id,
          parent,
          livello,
          'spesa',
          nome,
        ]);
      }
    });
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 11, 1),
    );
    Future<void> spesa(DateTime d, int cent, String categoria) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: d,
      descrizione: 'Spesa',
      categoryId: categoria,
    );
    // settimana dal 7 al 13 dicembre 2026; quella prima dal 30 novembre
    await spesa(DateTime(2026, 12, 7), 6000, 'c1a');
    await spesa(DateTime(2026, 12, 9), 4000, 'c1');
    await spesa(DateTime(2026, 12, 12), 2500, 'c2');
    await spesa(DateTime(2026, 12, 2), 10000, 'c2');
    await spesa(DateTime(2026, 12, 14), 99900, 'c2'); // settimana dopo: non conta
    await archivio.creaMovimento(
      accountId: conto,
      entrata: true,
      importoCent: 150000,
      data: DateTime(2026, 12, 10),
      descrizione: 'Stipendio',
    );
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -65000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 12, 15),
      accountId: conto,
    );

    final domenicaMattina = ArchivioAvvisi(archivio, oggi: () => DateTime(2026, 12, 13, 10));
    expect(await domenicaMattina.riepilogoSettimana(), isNull);

    final avvisi = ArchivioAvvisi(archivio, oggi: () => DateTime(2026, 12, 13, 19));
    final dati = await avvisi.datiSettimana(DateTime(2026, 12, 7));
    expect(dati.spesoCent, 12500);
    expect(dati.spesoPrimaCent, 10000);
    expect(dati.entrateCent, 150000);
    expect(dati.categorie, [('Alimentari', 10000), ('Trasporti', 2500)]);
    expect(dati.prossime, [('Affitto', DateTime(2026, 12, 15), 65000)]);

    final a = (await avvisi.riepilogoSettimana())!;
    expect(a.chiave, 'settimana:2026-12-07');
    expect(a.titolo, 'La tua settimana: ${formattaEuro(12500)} di spese');
    expect(a.testo, contains('+25% sulla settimana prima'));
    expect(a.testo, contains('Affitto ${formattaEuro(65000)} martedì'));
    // il lunedi' mattina e' ancora quella settimana
    final lunedi = ArchivioAvvisi(archivio, oggi: () => DateTime(2026, 12, 14, 8));
    expect((await lunedi.riepilogoSettimana())!.chiave, 'settimana:2026-12-07');

    // si puo' spegnere
    await avvisi.impostaSoglie(const SoglieAvvisi(riepilogoSettimana: false));
    expect((await avvisi.soglie()).riepilogoSettimana, isFalse);
  });

  test('salute finanziaria: dai movimenti, conti e prestiti', () async {
    final personale = await spazioPersonale();
    final adesso = DateTime.now();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 300000,
      dataSaldoIniziale: DateTime(adesso.year, adesso.month - 4),
    );
    await archivio.creaConto(spaceId: personale, nome: 'Prestito auto', tipo: 'prestito', saldoInizialeCent: -600000);
    for (var i = 1; i <= 3; i++) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(adesso.year, adesso.month - i, 27),
        descrizione: 'Stipendio',
      );
      // il giorno 3: dal 4 in poi il primo mese conterebbe come cominciato a meta'
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 150000,
        data: DateTime(adesso.year, adesso.month - i, 3),
        descrizione: 'Spese',
      );
    }
    final s = await archivio.consigli.salute();
    expect(s.datiSufficienti, isTrue);
    expect(s.mesiAnalizzati, 3);
    expect(s.entrateMensiliCent, 200000);
    expect(s.usciteMensiliCent, 150000);
    final perChiave = {for (final i in s.indicatori) i.chiave: i};
    expect(perChiave['risparmio']!.valore, '25%');
    // 300000 + 3 * 50000 = 450000 sul conto, 3 mesi di spese
    expect(s.fondo.liquidiCent, 450000);
    expect(s.fondo.mesiCoperti, 3);
    expect(perChiave['debiti']!.valore, formattaEuro(600000));
    expect(perChiave['debiti']!.livello, LivelloSalute.discreto);
  });

  test('soldi messi da parte: fuori dalle uscite ovunque, dentro il risparmio', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    for (final (chiave, parent, livello, conta) in [
      ('spesa.risparmio', null, 1, 0),
      ('spesa.risparmio.accantonamenti', 'spesa.risparmio', 2, 0),
      ('spesa.risparmio.accantonamenti.salvadanaio_revolut', 'spesa.risparmio.accantonamenti', 3, 0),
      ('spesa.altro', null, 1, 1),
      ('spesa.altro.varie', 'spesa.altro', 2, 1),
      ('spesa.altro.varie.rettifica_saldo', 'spesa.altro.varie', 3, 0),
      ('spesa.svago', null, 1, 1),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, conta_come_spesa) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave, conta],
      );
    }
    final adesso = DateTime.now();
    final mese = DateTime(adesso.year, adesso.month);
    Future<void> uscita(int cent, String chiave) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: mese,
      descrizione: chiave,
      categoryId: idCategoria(chiave),
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: true,
      importoCent: 200000,
      data: mese,
      descrizione: 'Stipendio',
    );
    await uscita(50000, 'spesa.risparmio.accantonamenti.salvadanaio_revolut');
    await uscita(30000, 'spesa.svago');
    await uscita(1000, 'spesa.altro.varie.rettifica_saldo');

    final t = await archivio.totaliMese(mese).first;
    expect(t.entrateCent, 200000);
    expect(t.usciteCent, 30000);
    expect(t.accantonatoCent, 50000);
    expect(t.risparmioCent, 170000);
    final andamento = await archivio.andamento(oggi: adesso).first;
    expect(andamento.last.$2.usciteCent, 30000);
    expect(andamento.last.$2.accantonatoCent, 50000);
    final analisi = await archivio.analisi(da: mese, a: mese).first;
    expect(analisi.totali[chiaveMese(mese)]!.usciteCent, 30000);
    expect(analisi.totali[chiaveMese(mese)]!.accantonatoCent, 50000);
    final widget = await datiWidget(archivio, adesso: adesso);
    expect(widget.speso, contains(formattaEuro(30000)));
  });

  test('ISEE e bollo: giacenza media, saldo al 31 dicembre, bollo per banca, interessi', () async {
    final personale = await spazioPersonale();
    final corrente = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 400000,
      dataSaldoIniziale: DateTime(2025, 1, 1),
    );
    await db.execute("UPDATE accounts SET istituto = 'Revolut' WHERE id = ?", [corrente]);
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Conto deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 1000000,
      dataSaldoIniziale: DateTime(2025, 1, 1),
    );
    await archivio.creaConto(spaceId: personale, nome: 'Contanti', tipo: 'contanti', saldoInizialeCent: 5000);
    // dal 1° luglio 2025 4.000 € in piu' sul corrente: media sopra i 5.000 €
    await archivio.creaMovimento(
      accountId: corrente,
      entrata: true,
      importoCent: 400000,
      data: DateTime(2025, 7, 1),
      descrizione: 'Bonifico',
    );
    await archivio.creaMovimento(
      accountId: deposito,
      entrata: true,
      importoCent: 5000,
      data: DateTime(2025, 12, 31),
      descrizione: 'Interessi maturati',
    );
    final giacenze = ArchivioGiacenze(archivio, oggi: () => DateTime(2026, 12, 9));
    final d = await giacenze.calcola(2025);
    expect(d.conti.map((c) => c.nome), unorderedEquals(['Revolut', 'Conto deposito'])); // niente contanti
    final r = d.conti.firstWhere((c) => c.id == corrente);
    expect(r.giacenza.completa, isTrue);
    expect(r.giacenza.saldoFineCent, 800000);
    expect(r.giacenza.giacenzaMediaCent, ((181 * 400000 + 184 * 800000) / 365).round());
    final bolloRevolut = d.bolli.firstWhere((b) => !b.proporzionale);
    expect(bolloRevolut.bolloCent, 3420);
    final bolloDep = d.bolli.firstWhere((b) => b.proporzionale);
    expect(bolloDep.bolloCent, 2000); // 0,20% di 10.000 €
    expect(d.bolloCent, 5420);
    final dep = d.conti.firstWhere((c) => c.id == deposito);
    expect(dep.interessiCent, 5000);
    expect(dep.tassoRicevuto, closeTo(0.5, 0.01));
    expect(d.anni, [2026, 2025]);

    await giacenze.impostaTasso(deposito, 2.5);
    final conTasso = (await giacenze.calcola(2026)).conti.firstWhere((c) => c.id == deposito);
    expect(conTasso.tassoLordo, 2.5);
    await giacenze.impostaTasso(deposito, null);
    expect((await giacenze.calcola(2026)).conti.firstWhere((c) => c.id == deposito).tassoLordo, isNull);

    // il conto deposito Revolut e' un sottoconto del corrente: niente 0,20%, conta con lui per i 34,20 €
    await db.execute('UPDATE accounts SET conto_padre_id = ? WHERE id = ?', [corrente, deposito]);
    final insieme = await giacenze.calcola(2025);
    expect(insieme.bolli.single.proporzionale, isFalse);
    expect(insieme.bolli.single.banca, 'Revolut');
    expect(insieme.bolli.single.conti, unorderedEquals(['Revolut', 'Conto deposito']));
    expect(insieme.bolloCent, 3420);
    expect(insieme.conti.firstWhere((c) => c.id == deposito).bolloProporzionale, isFalse);
  });

  test(
    'saldo disponibile senza deposito e salvadanai; fondo di emergenza senza i salvadanai degli obiettivi',
    () async {
      final personale = await spazioPersonale();
      final adesso = DateTime(2026, 12, 8, 10);
      Future<String> conto(String nome, String tipo, int cent) => archivio.creaConto(
        spaceId: personale,
        nome: nome,
        tipo: tipo,
        saldoInizialeCent: cent,
        dataSaldoIniziale: DateTime(2026, 12, 1),
      );
      await conto('Revolut', 'corrente', 150000);
      await conto('Deposito', 'risparmio', 1000000);
      final vacanze = await conto('Vacanze', 'salvadanaio', 80000);
      final imprevisti = await conto('Imprevisti', 'salvadanaio', 50000);
      await archivio.piani.salvaObiettivo(
        spaceId: personale,
        nome: 'Vacanze estive',
        importoCent: 200000,
        accountId: vacanze,
      );
      await archivio.piani.salvaObiettivo(
        spaceId: personale,
        nome: 'Fondo emergenza',
        importoCent: 300000,
        accountId: imprevisti,
      );

      // A: il disponibile e la previsione contano solo i conti di tutti i giorni
      expect(contoSpendibile('corrente'), isTrue);
      expect(contoSpendibile('risparmio'), isFalse);
      expect(contoSpendibile('salvadanaio'), isFalse);
      expect(contoSpendibile('investimenti'), isFalse);
      expect((await datiWidget(archivio, adesso: adesso)).saldo, formattaEuro(150000));
      final previsione = (await ArchivioPrevisione(archivio, orologio: () => adesso).calcola()).first.previsione;
      expect(previsione.saldoOggiCent, 150000);

      // B: il salvadanaio delle vacanze e' per l'obiettivo, quello degli imprevisti e' fondo
      expect(await contiPerObiettivi(archivio), {vacanze});
      final (piano, _) = await ArchivioPianoRisparmio(archivio, oggi: () => adesso).leggiDati();
      expect(piano.liquidiCent, 150000 + 1000000 + 50000);
      final consigli = await ArchivioConsigli(archivio, oggi: () => adesso).leggiDati();
      expect(consigli.saldoCorrentiCent, 150000);
      expect(consigli.saldoRisparmiCent, 1000000 + 50000);
    },
  );

  test('conto deposito: andamento del saldo, previsione a un anno e interessi mese per mese', () async {
    final personale = await spazioPersonale();
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 1000000,
      dataSaldoIniziale: DateTime(2026, 11, 20),
    );
    await archivio.creaMovimento(
      accountId: deposito,
      entrata: true,
      importoCent: 100000,
      data: DateTime(2026, 12, 5),
      descrizione: 'Versamento',
    );
    final interessi = ArchivioInteressiDeposito(archivio, oggi: () => DateTime(2026, 12, 20, 15));

    // senza interessi: solo il saldo fino a oggi
    var a = (await interessi.andamento(deposito))!;
    expect(a.impostazioni, isNull);
    expect(a.giorni.first, DateTime(2026, 11, 20));
    expect(a.giorni.last, DateTime(2026, 12, 20));
    expect(a.saldi.first, 1000000);
    expect(a.saldi[a.giorni.indexOf(DateTime(2026, 12, 4))], 1000000);
    expect(a.saldi[a.giorni.indexOf(DateTime(2026, 12, 5))], 1100000);
    expect(a.saldoCent, 1100000);
    expect(a.previsti, isEmpty);
    expect(a.mesi, isEmpty);
    expect(a.nettiInUnAnnoCent, isNull);

    // come Revolut, piano Metal
    await interessi.salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
    a = (await interessi.andamento(deposito))!;
    final registrati = {
      for (final r in await db.getAll(
        "SELECT data, importo_cent FROM transactions WHERE account_id = ? AND tipo = 'entrata' "
        "AND deleted_at IS NULL AND descrizione LIKE 'Interessi di%'",
        [deposito],
      ))
        (r['data'] as String).substring(0, 7): r['importo_cent'] as int,
    };
    expect(registrati.keys, {'2026-11', '2026-12'});
    expect([for (final m in a.mesi) m.mese], [DateTime(2026, 11), DateTime(2026, 12)]);
    expect([for (final m in a.mesi) m.nettiCent], [registrati['2026-11'], registrati['2026-12']]);
    for (final m in a.mesi) {
      expect(m.ritenutaCent, (m.lordiCent! * 0.26).floor());
    }
    expect(a.saldoCent, 1100000 + registrati['2026-11']! + registrati['2026-12']!);
    expect(a.nettiAnnoCent, registrati['2026-11']! + registrati['2026-12']!);
    expect(a.giorni, hasLength(31 + 365));
    expect(a.saldi[30], a.saldoCent);
    expect(a.saldi[31], isNull);
    expect(a.previsti[29], isNull);
    expect(a.previsti[30], a.saldoCent);
    expect(a.giorni.last, DateTime(2027, 12, 20));
    // 11.000 € al 2,50% lordo, al netto del 26%: circa 203,50 € in un anno
    expect(a.nettiInUnAnnoCent, inInclusiveRange(20350, 20600));
    expect(a.previsti.last, a.saldoCent + a.nettiInUnAnnoCent!);

    // un salvadanaio senza interessi: niente previsione
    final salvadanaio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Vacanze',
      tipo: 'salvadanaio',
      saldoInizialeCent: 5000,
      dataSaldoIniziale: DateTime(2026, 12, 20),
    );
    a = (await interessi.andamento(salvadanaio))!;
    expect(a.giorni, [DateTime(2026, 12, 20)]);
    expect(a.previsti, isEmpty);
    expect(await interessi.andamento('nessuno'), isNull);
  });

  test('conto deposito: dal saldo vero si capisce se Revolut ha cambiato il tasso', () async {
    final personale = await spazioPersonale();
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 1000000,
      dataSaldoIniziale: DateTime(2026, 11, 1),
    );
    final interessi = ArchivioInteressiDeposito(archivio, oggi: () => DateTime(2026, 12, 10, 12));
    final al = DateTime(2026, 12, 10);
    expect(
      await interessi.verifica(deposito, saldoBancaCent: 1000000, al: al),
      isNull,
      reason: 'senza interessi calcolati non c\'e\' nulla da controllare',
    );
    await interessi.salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
    int netti(double tasso, {DateTime? fino}) => calcolaInteressiDeposito(
      dal: DateTime(2026, 11, 1),
      saldoInizialeCent: 1000000,
      movimenti: const {},
      scaglioni: [Scaglione(null, tasso)],
      oggi: fino ?? al,
    ).fold(0, (t, m) => t + m.nettiCent);

    // la banca ha dato il 2,50%: tutto torna
    var v = (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.5), al: al))!;
    expect(v.esito, EsitoTasso.inLinea);
    expect(v.dal, DateTime(2026, 11, 1));
    expect(v.giorni, 39);
    expect(v.interessiCalcolatiCent, netti(2.5));
    expect(v.differenzaCent, 0);

    // ha dato il 2,25%: l'app lo riconosce dal saldo
    v = (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.25), al: al))!;
    expect(v.esito, EsitoTasso.tassoDiverso);
    expect(v.tassoLordo, 2.5);
    expect(v.tassoStimato, 2.25);
    expect(v.interessiVeriCent, netti(2.25));

    // 500 € in piu' non sono il tasso: manca un movimento
    expect(
      (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.5) + 50000, al: al))!.esito,
      EsitoTasso.nonSpiegabile,
    );

    // si usa il 2,25% dal primo novembre: gli interessi registrati si ricalcolano
    await interessi.cambiaTasso(deposito, dal: v.dal, tasso: 2.25);
    final imp = (await interessi.impostazioni(deposito))!;
    expect([for (final c in imp.cambi) (c.dal, c.tassoLordo)], [(DateTime(2026, 11, 1), 2.25)]);
    expect(imp.descrizione(cointestato: false), 'Metal, 2,25% lordo dal 1/11/2026');
    expect(ImpostazioniInteressi.daTesto(imp.comeTesto())!.cambi.single.dal, DateTime(2026, 11, 1));
    final registrati =
        (await db.get(
              "SELECT SUM(importo_cent) AS t FROM transactions WHERE account_id = ? AND tipo = 'entrata' "
              'AND deleted_at IS NULL',
              [deposito],
            ))['t']
            as int;
    expect(registrati, netti(2.25));
    expect(
      (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.25), al: al))!.esito,
      EsitoTasso.inLinea,
    );
    // un secondo cambio dallo stesso giorno sostituisce il primo
    expect(imp.conCambio(DateTime(2026, 11, 1), 2.0).cambi.map((c) => c.tassoLordo), [2.0]);

    // dopo un allineamento il controllo riparte da quel giorno
    await archivio.aggiornaValore(
      deposito,
      valoreCent: 1000000 + netti(2.25) + 7,
      data: al,
      descrizione: ArchivioInteressiDeposito.descrizioneAllineamento,
    );
    v = (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.25) + 7, al: al))!;
    expect(v.dal, al);
    expect(v.giorni, 0);
    expect(v.esito, EsitoTasso.inLinea);
    v = (await interessi.verifica(deposito, saldoBancaCent: 1000000, al: DateTime(2026, 12, 30)))!;
    expect(v.dal, al);
    expect(v.giorni, 20);
  });

  test('riepilogo del mese: entrate, spese col mese prima, messi da parte, interessi e categorie', () async {
    await db.writeTransaction((tx) async {
      for (final (id, nome) in [('c1', 'Alimentari'), ('c2', 'Casa')]) {
        await tx.execute('INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, NULL, 1, ?, ?)', [
          id,
          'spesa',
          nome,
        ]);
      }
    });
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Corrente',
      tipo: 'corrente',
      saldoInizialeCent: 500000,
      dataSaldoIniziale: DateTime(2027, 1, 1),
    );
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Deposito',
      tipo: 'risparmio',
      dataSaldoIniziale: DateTime(2027, 1, 1),
    );
    Future<void> spesa(DateTime d, int cent, String categoria) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: d,
      descrizione: 'Spesa',
      categoryId: categoria,
    );
    await spesa(DateTime(2027, 1, 15), 80000, 'c2');
    await archivio.creaMovimento(
      accountId: conto,
      entrata: true,
      importoCent: 200000,
      data: DateTime(2027, 2, 1),
      descrizione: 'Stipendio',
    );
    await spesa(DateTime(2027, 2, 3), 60000, 'c2');
    await spesa(DateTime(2027, 2, 10), 30000, 'c1');
    await spesa(DateTime(2027, 2, 20), 10000, 'c1');
    await spesa(DateTime(2027, 3, 1), 99900, 'c1'); // marzo: non conta
    await archivio.creaTrasferimento(
      daContoId: conto,
      aContoId: deposito,
      importoCent: 50000,
      data: DateTime(2027, 2, 5),
    );
    await archivio.creaTrasferimento(
      daContoId: deposito,
      aContoId: conto,
      importoCent: 10000,
      data: DateTime(2027, 2, 25),
    );
    // il deposito vale di piu' (rivalutazione scritta dall'app): non sono soldi messi da parte
    await archivio.aggiornaValore(
      deposito,
      valoreCent: 40000 + 60000,
      data: DateTime(2027, 2, 26),
      descrizione: descrizioneAggiornamentoPrezzi,
    );
    await ArchivioInteressiDeposito(
      archivio,
      oggi: () => DateTime(2027, 3, 1),
    ).salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
    final interessiFebbraio =
        (await db.get('SELECT importo_cent FROM transactions WHERE id = ?', [
              ArchivioInteressiDeposito.idMese(deposito, 2027, 2),
            ]))['importo_cent']
            as int;
    expect(interessiFebbraio, greaterThan(0));

    final avvisi = ArchivioAvvisi(archivio, oggi: () => DateTime(2027, 3, 1, 10));
    final dati = await avvisi.datiMese(DateTime(2027, 2));
    expect(dati.entrateCent, 200000 + interessiFebbraio);
    expect(dati.usciteCent, 100000);
    expect(dati.usciteMesePrimaCent, 80000);
    expect(dati.messiDaParteCent, 40000);
    expect(dati.interessiCent, interessiFebbraio);
    expect(dati.categorie, [('Casa', 60000), ('Alimentari', 40000)]);

    final a = (await avvisi.riepilogoMese())!;
    expect(a.chiave, 'mese:2027-02');
    expect(a.titolo, 'Il tuo febbraio: ti sono rimasti ${formattaEuro(100000 + interessiFebbraio)}');
    expect(a.testo, contains('(+25% su gennaio)'));
    expect(a.testo, contains('Messi da parte ${formattaEuro(40000)}.'));
    expect(a.testo, contains('Interessi del deposito ${formattaEuro(interessiFebbraio)}.'));
    // prima delle 9 del primo e dopo il quinto giorno non arriva
    expect(await ArchivioAvvisi(archivio, oggi: () => DateTime(2027, 3, 1, 8)).riepilogoMese(), isNull);
    expect(await ArchivioAvvisi(archivio, oggi: () => DateTime(2027, 3, 6, 10)).riepilogoMese(), isNull);

    // si puo' spegnere
    expect((await avvisi.soglie()).riepilogoMese, isTrue);
    await avvisi.impostaSoglie(const SoglieAvvisi(riepilogoMese: false));
    expect((await avvisi.soglie()).riepilogoMese, isFalse);
  });

  test('conto deposito Revolut: trasferimenti dal conto principale, testo imparato, interessi come la banca', () async {
    final personale = await spazioPersonale();
    final revolut = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 500000,
      dataSaldoIniziale: DateTime(2026, 12, 1),
    );
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Conto deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 1000000,
      dataSaldoIniziale: DateTime(2026, 12, 1),
      contoPadreId: revolut,
    );
    expect((await archivio.datiConto(deposito)).contoPadreId, revolut);
    Map<String, dynamic> tx(String ref, String importo, String data, String info, {bool entrata = false}) => {
      'entry_reference': ref,
      'transaction_amount': {'currency': 'EUR', 'amount': importo},
      'credit_debit_indicator': entrata ? 'CRDT' : 'DBIT',
      'status': 'BOOK',
      'booking_date': data,
      'remittance_information': [info],
    };
    Future<int> saldo(String id) async => (await archivio.conti().first).firstWhere((c) => c.id == id).saldoCent;

    await archivio.importaDaBanca(
      esito: leggiMovimentiBanca([
        tx('a', '300.00', '2026-12-05', 'Al conto deposito'),
        tx('b', '12.00', '2026-12-05', 'Bar Sport'),
        tx('c', '200.00', '2026-12-06', 'Trasferimento verso EUR Flessibile'),
      ]),
      accountId: revolut,
      nomeBanca: 'Revolut',
    );
    expect(await saldo(deposito), 1000000 + 30000);
    expect(await saldo(revolut), 500000 - 30000 - 1200 - 20000);
    expect((await archivio.totaliMese(DateTime(2026, 12)).first).usciteCent, 1200 + 20000);

    // un testo che l'app non conosce: lo si segna una volta dalla scheda del movimento
    VoceMovimento voce(String descrizione) =>
        movimentiCorrenti.firstWhere((m) => m.descrizione == descrizione && m.accountId == revolut);
    movimentiCorrenti = await archivio.movimenti().first;
    final sottoconto = (await archivio.sottoconti.elenco(contoPadreId: revolut)).single;
    expect(sottoconto.nome, 'Conto deposito');
    expect(await archivio.sottoconti.segnaTrasferimento(voce('Trasferimento verso EUR Flessibile'), sottoconto), 0);
    expect(await saldo(deposito), 1000000 + 30000 + 20000);
    expect((await archivio.totaliMese(DateTime(2026, 12)).first).usciteCent, 1200);
    movimentiCorrenti = await archivio.movimenti().first;
    expect(await archivio.sottoconti.nomeAltraGamba(voce('Trasferimento verso EUR Flessibile')), 'Conto deposito');

    // i prossimi con lo stesso testo vanno da soli
    await archivio.importaDaBanca(
      esito: leggiMovimentiBanca([
        tx('d', '100.00', '2026-12-08', 'Trasferimento verso EUR Flessibile'),
        tx('e', '50.00', '2026-12-09', 'Dal conto deposito', entrata: true),
      ]),
      accountId: revolut,
      nomeBanca: 'Revolut',
    );
    expect(await saldo(deposito), 1000000 + 30000 + 20000 + 10000 - 5000);

    // "non e' un trasferimento": sparisce la gamba nel deposito e la regola
    movimentiCorrenti = await archivio.movimenti().first;
    final ultimo = movimentiCorrenti.firstWhere(
      (m) =>
          m.descrizione == 'Trasferimento verso EUR Flessibile' &&
          m.data == DateTime(2026, 12, 8) &&
          m.accountId == revolut,
    );
    await archivio.segnaTrasferimento(ultimo, trasferimento: false);
    expect(await saldo(deposito), 1000000 + 30000 + 20000 - 5000);
    expect(await archivio.sottoconti.regole(), isEmpty);

    // interessi come Revolut, piano Metal: ogni giorno sul saldo di fine giornata
    final interessi = ArchivioInteressiDeposito(archivio, oggi: () => DateTime(2026, 12, 10));
    expect(await interessi.aggiorna(), 0, reason: 'senza impostazioni niente interessi');
    await db.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
      'interessi_deposito:$deposito',
      const ImpostazioniInteressi(piano: PianoRevolut.metal).comeTesto(),
    ]);
    expect(await interessi.aggiorna(), 1);
    final riga = await db.get(
      'SELECT t.id, t.tipo, t.data, t.importo_cent, t.descrizione, t.note, s.category_id FROM transactions t '
      'JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL '
      'WHERE t.account_id = ? AND t.deleted_at IS NULL AND t.tipo = ?',
      [deposito, 'entrata'],
    );
    expect(riga['id'], ArchivioInteressiDeposito.idMese(deposito, 2026, 12));
    expect(riga['descrizione'], 'Interessi di dicembre 2026');
    expect(riga['data'], '2026-12-10'); // accredito di ieri, arrivato oggi
    expect(riga['category_id'], idCategoria('entrata.patrimonio.rendimenti.interessi_sul_conto'));
    expect(riga['note'], startsWith(ArchivioInteressiDeposito.firma));
    // 9 giorni su circa 10.400 € al 2,50% lordo: circa 6,4 € lordi, 4,7 € netti
    expect(riga['importo_cent'] as int, inInclusiveRange(460, 480));
    expect(await interessi.aggiorna(), 0, reason: 'niente da cambiare');
    // il giorno dopo l'entrata del mese cresce
    final domani = ArchivioInteressiDeposito(archivio, oggi: () => DateTime(2026, 12, 11));
    expect(await domani.aggiorna(), 1);
    expect(
      (await db.get('SELECT importo_cent FROM transactions WHERE id = ?', [riga['id']]))['importo_cent'] as int,
      greaterThan(riga['importo_cent'] as int),
    );
    // "Aggiorna saldo" con gli interessi gia' calcolati: una correzione, non altri interessi
    await archivio.aggiornaValore(
      deposito,
      valoreCent: await saldo(deposito) + 3,
      data: DateTime(2026, 12, 11),
      descrizione: 'Allineamento al saldo della banca',
    );
    expect(
      (await db.getAll("SELECT 1 FROM transactions WHERE account_id = ? AND tipo = 'entrata'", [deposito])).length,
      1,
    );
    // senza interessi automatici la differenza in piu' e' un'entrata "Interessi"
    await domani.salva(deposito, null);
    expect(
      await db.getAll("SELECT 1 FROM transactions WHERE account_id = ? AND tipo = 'entrata' AND deleted_at IS NULL", [
        deposito,
      ]),
      isEmpty,
    );
    await archivio.aggiornaValore(
      deposito,
      valoreCent: await saldo(deposito) + 470,
      data: DateTime(2026, 12, 11),
      interessi: true,
    );
    final manuali = await db.get(
      "SELECT descrizione, importo_cent FROM transactions WHERE account_id = ? AND tipo = 'entrata' "
      'AND deleted_at IS NULL',
      [deposito],
    );
    expect((manuali['descrizione'], manuali['importo_cent']), ('Interessi', 470));
  });

  test('50/30/20, autonomia, spese insolite, data degli obiettivi e patrimonio tra 12 mesi', () async {
    final personale = await spazioPersonale();
    final adesso = DateTime.now();
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    for (final (chiave, parent, livello, necessita) in [
      ('spesa.casa', null, 1, null),
      ('spesa.casa.alimentari', 'spesa.casa', 2, 'essenziale'),
      ('spesa.trasporti', null, 1, null),
      ('spesa.trasporti.carburante', 'spesa.trasporti', 2, 'importante'),
      ('spesa.svago', null, 1, null),
      ('spesa.svago.ristoranti', 'spesa.svago', 2, 'discrezionale'),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, necessita) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave, necessita],
      );
    }
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 300000,
      dataSaldoIniziale: DateTime(oggi.year, oggi.month - 7, 1),
    );
    Future<void> uscita(DateTime d, int cent, String chiave, String descrizione) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: d,
      descrizione: descrizione,
      categoryId: idCategoria(chiave),
    );
    for (var i = 1; i <= 6; i++) {
      final m = DateTime(oggi.year, oggi.month - i);
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(m.year, m.month, 27),
        descrizione: 'Stipendio',
      );
      await uscita(DateTime(m.year, m.month, 3), 30000, 'spesa.casa.alimentari', 'ESSELUNGA 1234');
      await uscita(DateTime(m.year, m.month, 17), 30000, 'spesa.casa.alimentari', 'ESSELUNGA 99');
      await uscita(DateTime(m.year, m.month, 10), 30000, 'spesa.trasporti.carburante', 'Distributore');
      await uscita(DateTime(m.year, m.month, 20), 60000, 'spesa.svago.ristoranti', 'Pizzeria Esempio');
    }
    // una spesa enorme nello stesso supermercato, oggi
    await uscita(oggi, 80000, 'spesa.casa.alimentari', 'ESSELUNGA 5');

    final s = await archivio.consigli.salute();
    final r = s.regola!;
    expect(r.entrateCent, 200000);
    expect(r.necessitaCent, 90000);
    expect(r.desideriCent, 60000);
    expect(r.risparmioCent, 50000);
    expect(r.rispettata, isTrue);
    final a = s.autonomia!;
    // 300.000 + 6 * 50.000 - 80.000 sul conto, 1.500 € di spese al mese, 900 € necessarie
    expect(a.liquidiCent, 520000);
    expect(a.mesi, closeTo(520000 / 150000, 0.001));
    expect(a.mesiSoloNecessita, closeTo(520000 / 90000, 0.001));

    final consigli = await archivio.consigli.calcola();
    final insolita = consigli.where((c) => c.tipo == 'spesa_anomala').toList();
    expect(insolita, hasLength(1));
    expect(insolita.single.titolo, contains(formattaEuro(80000)));

    final piani = ArchivioPiani(archivio);
    final id = await piani.salvaObiettivo(spaceId: personale, nome: 'Auto', importoCent: 300000);
    await db.execute('UPDATE goals SET created_at = ? WHERE id = ?', [
      DateTime(oggi.year, oggi.month, oggi.day - 120).toUtc().toIso8601String(),
      id,
    ]);
    for (final giorni in [80, 50, 20]) {
      await piani.versa(
        goalId: id,
        spaceId: personale,
        importoCent: 30000,
        data: DateTime(oggi.year, oggi.month, oggi.day - giorni),
      );
    }
    final o = (await piani.elencoObiettivi()).single.andamento;
    expect(o.ritmoMensileCent, (90000 * 30.44 / 90).round());
    expect(o.dataPrevista, DateTime(oggi.year, oggi.month + 7)); // 2.100 € a 304 € al mese
    expect(o.mesiOltreScadenza, isNull);

    final andamento = await archivio.patrimonio.calcola(dal: DateTime(oggi.year, oggi.month, oggi.day - 180), al: oggi);
    final p = proiettaPatrimonio(giorni: andamento.giorni, totale: andamento.totale, oggi: oggi)!;
    expect(p.oggiCent, 520000);
    expect(p.alMeseCent, greaterThan(20000)); // circa 500 € al mese messi da parte
    expect(p.alMeseCent, lessThan(80000));
  });

  test('flusso dei soldi e calendario delle spese', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    final risparmi = await archivio.creaConto(spaceId: personale, nome: 'Risparmi', tipo: 'risparmio');
    for (final (chiave, parent, livello, tipo, conta) in [
      ('spesa.casa', null, 1, 'spesa', 1),
      ('spesa.casa.abitazione', 'spesa.casa', 2, 'spesa', 1),
      ('spesa.casa.abitazione.affitto', 'spesa.casa.abitazione', 3, 'spesa', 1),
      ('spesa.alimentari', null, 1, 'spesa', 1),
      ('spesa.alimentari.spesa', 'spesa.alimentari', 2, 'spesa', 1),
      ('spesa.risparmio', null, 1, 'spesa', 0),
      ('spesa.risparmio.accantonamenti', 'spesa.risparmio', 2, 'spesa', 0),
      ('entrata.lavoro', null, 1, 'entrata', 1),
      ('entrata.lavoro.stipendio', 'entrata.lavoro', 2, 'entrata', 1),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, conta_come_spesa) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          tipo,
          chiave.split('.').last,
          chiave,
          conta,
        ],
      );
    }
    Future<String> mov(int cent, int giorno, String desc, String? cat, {bool entrata = false}) =>
        archivio.creaMovimento(
          accountId: conto,
          entrata: entrata,
          importoCent: cent,
          data: DateTime(2026, 11, giorno),
          descrizione: desc,
          categoryId: cat == null ? null : idCategoria(cat),
        );
    await mov(200000, 27, 'Stipendio', 'entrata.lavoro.stipendio', entrata: true);
    final affitto = await mov(70000, 2, 'Affitto', 'spesa.casa.abitazione.affitto');
    await db.execute("UPDATE transactions SET recurrence_id = 'r1' WHERE id = ?", [affitto]);
    await mov(4000, 2, 'Supermercato', 'spesa.alimentari.spesa');
    await mov(6000, 10, 'Supermercato', 'spesa.alimentari.spesa');
    await mov(30000, 20, 'Versamento risparmi', 'spesa.risparmio.accantonamenti');
    await archivio.creaTrasferimento(
      daContoId: conto,
      aContoId: risparmi,
      importoCent: 10000,
      data: DateTime(2026, 11, 21),
    );
    await mov(1000, 5, 'Fuori periodo', 'spesa.alimentari.spesa');
    await db.execute("UPDATE transactions SET data = '2026-10-31' WHERE descrizione = 'Fuori periodo'");

    final f = await archivio.flusso(da: DateTime(2026, 11), a: DateTime(2026, 12)).first;
    expect([for (final n in f.ingressi) (n.nome, n.cent)], [('stipendio', 200000)]);
    expect(
      [for (final n in f.uscite) (n.nome, n.cent, n.tipo)],
      [
        ('casa', 70000, TipoNodo.spesa),
        ('alimentari', 10000, TipoNodo.spesa),
        ('Messo da parte', 30000, TipoNodo.accantonato),
        ('Rimasto', 90000, TipoNodo.rimasto),
      ],
    );

    var c = await archivio.calendario(DateTime(2026, 11)).first;
    expect(c.giorni, hasLength(30));
    expect(c.giorni[1].spesoCent, 74000);
    expect(c.giorni[1].movimenti, 2);
    expect(c.giorni[9].spesoCent, 6000);
    expect(c.giorni[19].spesoCent, 0); // i versamenti nei risparmi non sono spese
    expect(c.totaleCent, 80000);
    c = await archivio.calendario(DateTime(2026, 11), senzaFisse: true).first;
    expect(c.giorni[1].spesoCent, 4000);

    final giorno = await archivio.speseDelGiorno(DateTime(2026, 11, 2));
    expect(
      [for (final x in giorno) (x.descrizione, x.importoCent, x.fissa)],
      [('Affitto', 70000, true), ('Supermercato', 4000, false)],
    );
  });

  test('mese cominciato a meta\' e mese normale: piano di risparmio, salute e Analisi raccontano lo stesso', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 9, 15),
    );
    Future<void> m(DateTime data, int cent, {bool entrata = false}) => archivio.creaMovimento(
      accountId: conto,
      entrata: entrata,
      importoCent: cent,
      data: data,
      descrizione: entrata ? 'Stipendio' : 'Spese',
    );
    // banca collegata il 15 settembre: di settembre c'e' solo mezzo mese
    await m(DateTime(2026, 9, 15), 20000);
    await m(DateTime(2026, 9, 27), 50000, entrata: true);
    await m(DateTime(2026, 10, 27), 200000, entrata: true);
    await m(DateTime(2026, 10, 5), 120000);
    await m(DateTime(2026, 11, 27), 240000, entrata: true);
    await m(DateTime(2026, 11, 5), 140000);
    await m(DateTime(2026, 12, 5), 30000);
    DateTime oggi() => DateTime(2026, 12, 10, 9);

    expect(await archivio.meseParziale(), '2026-09');
    // mese normale: media di ottobre e novembre, settembre (parziale) e dicembre (in corso) fuori
    final (piano, _) = await ArchivioPianoRisparmio(archivio, oggi: oggi).leggiDati();
    expect(piano.entrateAbitualiCent, 220000);
    final consigli = await ArchivioConsigli(archivio, oggi: oggi).leggiDati();
    expect(consigli.entrateAbitualiCent, 220000);
    expect(consigli.mesi.where((x) => !x.vuoto).map((x) => x.mese.month), [10, 11]);
    final salute = calcolaSalute(consigli);
    expect(salute.entrateMensiliCent, 220000);
    expect(salute.mesiAnalizzati, 2);
    final analisi = await archivio.analisi(da: DateTime(2026, 1), a: DateTime(2026, 12)).first;
    expect(analisi.meseParziale, '2026-09');

    // con le entrate scritte a mano vincono quelle, dappertutto
    await ArchivioPianoRisparmio(archivio).scriviEntrateAbituali(250000);
    expect((await ArchivioConsigli(archivio, oggi: oggi).leggiDati()).entrateAbitualiCent, 250000);
    expect(
      ArchivioPianoRisparmio.entrateNormali(
        {'2026-09': 50000, '2026-10': 200000, '2026-11': 240000, '2026-12': 999},
        meseCorrente: '2026-12',
        meseParziale: '2026-09',
      ),
      220000,
    );
    // senza altri mesi il parziale resta l'unico dato
    expect(
      ArchivioPianoRisparmio.entrateNormali({'2026-09': 50000}, meseCorrente: '2026-12', meseParziale: '2026-09'),
      50000,
    );
    // con sei mesi la mediana: una tredicesima non la sposta
    final sei = {for (var mese = 5; mese <= 10; mese++) '2026-${mese.toString().padLeft(2, '0')}': 200000};
    sei['2026-11'] = 450000;
    expect(ArchivioPianoRisparmio.entrateNormali(sei, meseCorrente: '2026-12'), 200000);
  });

  test('quanto posso spendere: saldo meno scadenze fino allo stipendio e piano del mese', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 150000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    await archivio.creaConto(
      spaceId: personale,
      nome: 'Deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 500000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    for (final mese in [9, 10, 11]) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(2026, mese, 27),
        descrizione: 'Stipendio',
      );
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 200000,
        data: DateTime(2026, mese, 28),
        descrizione: 'Spese del mese',
      );
    }
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -60000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: conto,
    );
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'stipendio',
      nome: 'Stipendio',
      importoCent: 200000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 27),
      accountId: conto,
      testo: 'stipendio',
    );
    DateTime oggi() => DateTime(2026, 12, 10, 9);
    final s = (await ArchivioSpendibile(archivio, orologio: oggi).calcola())!;
    // il deposito non conta; l'affitto del 15 si'; il periodo finisce il 26, prima dello stipendio
    expect(s.saldoCent, 150000);
    expect(s.alProssimoStipendio, isTrue);
    expect(s.fino, DateTime(2026, 12, 26));
    expect(s.giorni, 17);
    expect(s.voci.map((v) => v.nome), ['Affitto']);
    expect(s.speseFisseCent, -60000);
    final piano = (await ArchivioPianoRisparmio(archivio, oggi: oggi).calcola()).piano;
    expect(s.pianoCent, piano.mancanteCent);
    expect(s.spendibileCent, 150000 - 60000 - piano.mancanteCent);
    expect(s.alGiornoCent, s.spendibileCent ~/ 17);
  });

  test('previsione: fascia dalle spese variabili e com\'e\' andata il mese scorso', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    // 9 spese da 10 € tra il 10 settembre e il 18 ottobre
    for (var i = 0; i < 9; i++) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 1000,
        data: DateTime(2026, 9 + i ~/ 5, 10 + i),
        descrizione: 'Spesa',
      );
    }
    final (affitto, _) = await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -70000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: conto,
    );
    // a novembre: l'affitto pagato il 15 e una spesa il 20
    await db.execute(
      "INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione, recurrence_id) "
      "VALUES ('aff-nov', ?, ?, '2026-11-15', -70000, 'uscita', 'registrato', 'Affitto', ?)",
      [personale, conto, affitto],
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 5000,
      data: DateTime(2026, 11, 20),
      descrizione: 'Spesa',
    );
    final previsione = ArchivioPrevisione(archivio, orologio: () => DateTime(2026, 12, 8, 10));
    final oggi = (await previsione.calcola()).first.previsione;
    expect(oggi.conFascia, isTrue);
    expect(oggi.saldoFinaleBassoCent, lessThan(oggi.saldoFinaleCent));
    expect(oggi.saldoFinaleAltoCent, greaterThanOrEqualTo(oggi.saldoFinaleCent));

    // il 1° novembre: saldo 910 €, affitto da pagare e 1,73 € al giorno di spese
    // variabili (90 € sui 52 giorni dal 10 settembre al 31 ottobre) per i 29 giorni che restano
    final a = (await previsione.accuratezza())!;
    expect(a.mese, DateTime(2026, 11));
    expect(a.previstoCent, 91000 - 70000 - 29 * 173);
    expect(a.realeCent, 91000 - 70000 - 5000);
    expect(a.scartoCent, 16000 - a.previstoCent);
    expect(a.usciteMeseCent, 75000);
    expect(a.dentroLaFascia, isTrue);
    expect(a.scartoSulleUscite, closeTo(a.scartoCent.abs() / 75000, 0.0001));
    // per lo spazio personale e' lo stesso conto
    expect((await previsione.accuratezza(tipoSpazio: 'personale'))!.realeCent, 16000);
    // senza dati nel mese scorso niente confronto
    final prima = ArchivioPrevisione(archivio, orologio: () => DateTime(2026, 9, 20));
    expect(await prima.accuratezza(), isNull);
  });

  test('salute: scadenze dei prossimi 30 giorni e storico del punteggio', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 50000,
      dataSaldoIniziale: DateTime(2026, 8, 1),
    );
    for (final mese in [9, 10, 11]) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(2026, mese, 27),
        descrizione: 'Stipendio',
      );
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 150000,
        data: DateTime(2026, mese, 3),
        descrizione: 'Spese',
      );
    }
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -70000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: conto,
    );
    final consigli = ArchivioConsigli(archivio, oggi: () => DateTime(2026, 12, 10, 9));
    final dati = await consigli.leggiDati();
    // l'affitto del 15 dicembre, non quello del 15 gennaio
    expect(dati.prossimeScadenzeCent, 70000);
    final s = await consigli.salute();
    final copertura = s.indicatori.singleWhere((i) => i.chiave == 'copertura');
    // sul conto 200.000 di saldo: coperto
    expect(copertura.valore, 'Coperte');
    expect(copertura.punti, 5);
    expect(s.indicatori.singleWhere((i) => i.chiave == 'regolarita').valore, '±0%');
    expect(s.indicatori.fold<int>(0, (t, i) => t + i.massimo), 100);
    // il punteggio del mese resta sul dispositivo; con un mese prima si vede la differenza
    expect(await consigli.storicoPunteggio(), {'2026-12': s.punteggio});
    await db.execute('UPDATE impostazioni SET valore = ? WHERE id = ?', [
      '{"2026-11": ${s.punteggio - 7}, "2026-12": ${s.punteggio}}',
      'salute_storico',
    ]);
    final con = await consigli.osservaSaluteConStorico().first;
    expect(con.rispettoAlMeseScorso, 7);
    expect(con.perMese.map((x) => x.$1.month), [11, 12]);
  });

  test(
    'fondo emergenza su misura: risposte salvate, salute e piano con i mesi su misura, tasso del deposito',
    () async {
      final personale = await spazioPersonale();
      // sul conto 2.000 + 3 x (2.000 - 1.000) = 5.000 €: 5 mesi di spese
      final conto = await archivio.creaConto(
        spaceId: personale,
        nome: 'Conto',
        tipo: 'corrente',
        saldoInizialeCent: 200000,
        dataSaldoIniziale: DateTime(2026, 8, 1),
      );
      for (final mese in [9, 10, 11]) {
        await archivio.creaMovimento(
          accountId: conto,
          entrata: true,
          importoCent: 200000,
          data: DateTime(2026, mese, 27),
          descrizione: 'Stipendio',
        );
        // dal giorno 2: un primo mese che comincia dal 4 in poi conterebbe come parziale
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 100000,
          data: DateTime(2026, mese, 2),
          descrizione: 'Spese',
        );
      }
      final consigli = ArchivioConsigli(archivio, oggi: () => DateTime(2026, 12, 10));
      // senza risposte: consiglio generico, 6 mesi
      var salute = await consigli.salute();
      expect(salute.fondo.mesiObiettivo, 6);
      expect(salute.fondo.suMisura, isFalse);
      expect(salute.variabilitaEntrate, 0);
      expect(await archivio.fondoEmergenza.mesiScelti(), isNull);
      expect((await archivio.pianoRisparmio.calcola()).piano.mesiFondo, IntensitaRisparmio.forte.mesiFondo);

      // entrate non garantite e un reddito solo: 3 + 3 + 1 = 7 mesi, dappertutto
      await archivio.fondoEmergenza.salvaProfilo(const ProfiloFondo(lavoroStabile: false, dueRedditi: false));
      expect((await archivio.fondoEmergenza.profilo()).lavoroStabile, isFalse);
      expect(await archivio.fondoEmergenza.mesiScelti(), 7);
      salute = await consigli.salute();
      expect(salute.fondo.mesiObiettivo, 7);
      expect(salute.fondo.suMisura, isTrue);
      expect(salute.fondo.obiettivoCent, salute.fondo.speseMensiliCent * 7);
      expect(salute.indicatori.singleWhere((i) => i.chiave == 'fondo').spiegazione, contains('7 mesi'));
      final piani = await archivio.pianoRisparmio.calcola();
      for (final p in piani.perIntensita.values) {
        expect(p.mesiFondo, 7);
      }
      final c = await consigli.calcola();
      final fondo = c.where((x) => x.tipo == 'fondo_emergenza').single;
      expect(fondo.titolo, contains('per te ne servono 7'));
      // azzerate le risposte si torna al generico
      await archivio.fondoEmergenza.salvaProfilo(const ProfiloFondo());
      expect(await archivio.fondoEmergenza.mesiScelti(), isNull);
      expect((await consigli.salute()).fondo.mesiObiettivo, 6);

      // tasso migliore tra i depositi: nessuno, poi il Metal al 2,50%
      expect(await archivio.interessiDeposito.tassoMigliore(), (0.0, 'nessun conto deposito'));
      final deposito = await archivio.creaConto(
        spaceId: personale,
        nome: 'Deposito',
        tipo: 'risparmio',
        saldoInizialeCent: 1000000,
        dataSaldoIniziale: DateTime(2026, 11, 1),
      );
      await archivio.interessiDeposito.salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
      expect(await archivio.interessiDeposito.tassoMigliore(), (2.5, 'conto Deposito'));
    },
  );
}
