import 'aiuti/tutto_archivio.dart';

void main() {
  preparaBanco();

  test('primo avvio, import Revolut e saldi uguali a quelli della banca', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final cointestato = await archivio.creaConto(
      spaceId: coppia,
      nome: 'Revolut cointestato',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut personale',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    final salvadanaio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Salvadanaio Revolut',
      tipo: 'salvadanaio',
      istituto: 'Revolut',
    );

    final spazi = await archivio.spazi().first;
    expect(spazi.map((s) => s.nome), ['Coppia', 'Personale']);
    expect(spazi.first.condiviso, isTrue);

    final r = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio, ProdottoRevolut.risparmi: salvadanaio},
      nomeFile: 'estratto.csv',
    );
    expect(r.importati, 14);
    expect(r.giaPresenti, 0);
    expect(r.saldiImpostati, 2);

    final conti = {for (final c in await archivio.conti().first) c.id: c};
    expect(conti[mio]!.saldoCent, 20801); // saldo finale dell'estratto
    expect(conti[salvadanaio]!.saldoCent, 0);
    expect(conti[cointestato]!.saldoCent, 0);
    expect(conti[cointestato]!.spazioCondiviso, isTrue);
    expect(conti[mio]!.spazioCondiviso, isFalse);

    // stesso file di nuovo: nessun doppione, saldi invariati
    final di2 = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio, ProdottoRevolut.risparmi: salvadanaio},
      nomeFile: 'estratto.csv',
    );
    expect(di2.importati, 0);
    expect(di2.giaPresenti, 14);
    expect(di2.saldiImpostati, 0);
    expect((await archivio.conti().first).firstWhere((c) => c.id == mio).saldoCent, 20801);

    final movimenti = await archivio.movimenti().first;
    expect(movimenti, hasLength(14));
    final canone = movimenti.firstWhere((m) => m.descrizione == 'Canone piano Metal');
    expect(canone.importoCent, -999);
    expect(canone.categorie, isEmpty); // il nome arriva con le categorie sincronizzate
    expect(movimenti.where((m) => m.tipo == 'giroconto'), isNotEmpty);

    final totali = await archivio.totaliMese(DateTime(2026, 11)).first;
    var entrate = 0, uscite = 0;
    for (final m in esito.movimenti) {
      if (m.tipo == TipoMovimento.entrata) entrate += m.importoCent;
      if (m.tipo == TipoMovimento.uscita || m.tipo == TipoMovimento.rimborso) uscite -= m.importoCent;
    }
    expect(totali.entrateCent, entrate);
    expect(totali.usciteCent, uscite);
    expect(totali.entrateCent, 180000);
    expect((await archivio.totaliMese(DateTime(2026, 10)).first).usciteCent, 0);
  });

  test('categorizzazione: un movimento, i simili e i prossimi import', () async {
    // categorie di sistema come arrivano dalla sincronizzazione
    final abbonamenti = idCategoria('spesa.abbonamenti_digitali.streaming.musica');
    final stipendio = idCategoria('entrata.lavoro.lavoro_dipendente.stipendio');
    await db.writeTransaction((tx) async {
      for (final (id, parent, livello, tipo, nome) in [
        ('m1', null, 1, 'spesa', 'Altro'),
        ('m1c', 'm1', 2, 'spesa', 'Varie'),
        (idCategoria(CategoriePredefinite.daCategorizzare), 'm1c', 3, 'spesa', 'Da categorizzare'),
        ('m2', null, 1, 'spesa', 'Abbonamenti digitali'),
        ('m2c', 'm2', 2, 'spesa', 'Streaming'),
        (abbonamenti, 'm2c', 3, 'spesa', 'Musica'),
        ('e1', null, 1, 'entrata', 'Lavoro'),
        ('e1c', 'e1', 2, 'entrata', 'Lavoro dipendente'),
        (stipendio, 'e1c', 3, 'entrata', 'Stipendio'),
        (idCategoria(CategoriePredefinite.entrataVaria), 'e1c', 3, 'entrata', 'Varie'),
      ]) {
        await tx.execute('INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, ?, ?, ?, ?)', [
          id,
          parent,
          livello,
          tipo,
          nome,
        ]);
      }
    });
    await inviaModifiche(db, ScrittoreFinto()); // sul server esistono gia'

    final albero = await archivio.categorie().first;
    expect(albero.nomeCompleto(abbonamenti), 'Abbonamenti digitali › Streaming › Musica');
    expect(albero.foglie('spesa').map((c) => c.nome), containsAll(['Musica', 'Da categorizzare']));
    expect(albero.foglie('spesa').map((c) => c.nome), isNot(contains('Streaming')));

    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );

    var movimenti = await archivio.movimenti().first;
    final daFare = movimenti.where((m) => m.daCategorizzare).length;
    expect(daFare, greaterThan(5));
    final google = movimenti.firstWhere((m) => m.descrizione == 'Google' && m.importoCent < 0);
    expect(google.daCategorizzare, isTrue);
    // le commissioni hanno gia' la loro categoria
    expect(movimenti.firstWhere((m) => m.descrizione == 'Canone piano Metal').daCategorizzare, isFalse);

    // un solo movimento
    await archivio.assegnaCategoria(google, abbonamenti);
    movimenti = await archivio.movimenti().first;
    expect(movimenti.firstWhere((m) => m.id == google.id).categoryId, abbonamenti);
    expect(movimenti.firstWhere((m) => m.id == google.id).categorie, 'Musica');

    // tutti i simili: il rimborso di Google Play e' una spesa negativa della stessa categoria
    final r = await archivio.creaRegolaEApplica(
      spaceId: personale,
      testo: 'google',
      categoryId: abbonamenti,
      tipoCategoria: 'spesa',
    );
    expect(r.aggiornati, 1);
    movimenti = await archivio.movimenti().first;
    expect(movimenti.firstWhere((m) => m.importoCent == 799).categoryId, abbonamenti);

    final s = await archivio.creaRegolaEApplica(
      spaceId: personale,
      testo: 'azienda esempio',
      categoryId: stipendio,
      tipoCategoria: 'entrata',
    );
    expect(s.aggiornati, 1);
    expect((await archivio.regole()).map((r) => r.testi.single), containsAll(['google', 'azienda esempio']));

    // le regole partono verso il server come JSON, non come testo
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    final regoleInviate = scrittore.valori['rules']!;
    expect(regoleInviate.first['condizioni'], isA<Map<String, dynamic>>());
    expect(regoleInviate.first['azioni'], {'category_id': abbonamenti});

    // un nuovo conto con lo stesso estratto: le regole lavorano da sole
    final altro = await archivio.creaConto(spaceId: personale, nome: 'Prova', tipo: 'corrente');
    final nuovo = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: altro},
      nomeFile: 'estratto.csv',
    );
    expect(nuovo.categorizzati, 3); // Google, rimborso Google Play, stipendio
  });

  test('movimenti a mano: spesa, entrata, trasferimento tra spazi, modifica ed eliminazione', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut personale',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final contanti = await archivio.creaConto(
      spaceId: personale,
      nome: 'Contanti',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    final comune = await archivio.creaConto(
      spaceId: coppia,
      nome: 'Cointestato',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final cibo = idCategoria('spesa.alimentari.supermercato.supermercato');
    final giorno = DateTime(2026, 12, 5);

    await archivio.creaMovimento(
      accountId: contanti,
      entrata: false,
      importoCent: 1250,
      data: giorno,
      descrizione: 'Mercato',
      categoryId: cibo,
    );
    await archivio.creaMovimento(accountId: mio, entrata: true, importoCent: 5000, data: giorno, descrizione: 'Regalo');
    await archivio.creaTrasferimento(daContoId: mio, aContoId: comune, importoCent: 30000, data: giorno);
    await archivio.creaTrasferimento(
      daContoId: mio,
      aContoId: contanti,
      importoCent: 5000,
      data: giorno,
      descrizione: 'Prelievo',
    );

    final elenco = await archivio.movimenti().first;
    expect(elenco, hasLength(6));
    expect(elenco.every((m) => m.manuale), isTrue);
    final mercato = elenco.firstWhere((m) => m.descrizione == 'Mercato');
    expect(mercato.importoCent, -1250);
    expect(mercato.categoryId, cibo);
    expect(
      elenco.firstWhere((m) => m.descrizione == 'Regalo').categoryId,
      idCategoria(CategoriePredefinite.entrataVaria),
    );
    // il trasferimento verso il cointestato: due gambe, una per spazio, fuori dai totali
    final versamento = elenco.where((m) => m.descrizione == 'Trasferimento').toList();
    expect(versamento.map((m) => m.importoCent).toSet(), {-30000, 30000});
    expect(versamento.map((m) => m.spaceId).toSet(), {personale, coppia});
    expect(versamento.first.girocontoId, versamento.last.girocontoId);
    final totali = await archivio.totaliMese(DateTime(2026, 12)).first;
    expect((totali.entrateCent, totali.usciteCent), (5000, 1250));
    final saldi = {for (final c in await archivio.conti().first) c.nome: c.saldoCent};
    expect(saldi, {'Cointestato': 30000, 'Revolut personale': 5000 - 30000 - 5000, 'Contanti': 5000 - 1250});
    final mieRighe = await db.getAll("SELECT pagato_da FROM transactions WHERE account_id = ?", [comune]);
    expect(mieRighe.single['pagato_da'], isNull, reason: 'sul cointestato decide la sezione coppia');

    // modifica: il trasferimento cambia anche l'altra gamba
    final prelievo = elenco.firstWhere((m) => m.descrizione == 'Prelievo' && m.importoCent < 0);
    await archivio.modificaMovimento(prelievo, importoCent: 6000, data: DateTime(2026, 12, 6), descrizione: 'Bancomat');
    final dopo = await archivio.movimenti().first;
    final gambe = dopo.where((m) => m.girocontoId == prelievo.girocontoId).toList();
    expect(gambe.map((m) => (m.importoCent, m.descrizione, m.data)).toSet(), {
      (-6000, 'Bancomat', DateTime(2026, 12, 6)),
      (6000, 'Bancomat', DateTime(2026, 12, 6)),
    });
    await archivio.modificaMovimento(mercato, importoCent: 1500, data: giorno, descrizione: 'Mercato rionale');
    final split = await archivio.righeDi(mercato.id);
    expect(split.single.importoCent, -1500);

    // eliminazione: anche l'altra gamba
    await archivio.eliminaMovimento(gambe.first);
    expect((await archivio.movimenti().first).where((m) => m.girocontoId == prelievo.girocontoId), isEmpty);
    // i movimenti importati non si modificano
    final importato = VoceMovimento(
      id: 'x',
      data: giorno,
      descrizione: 'Banca',
      importoCent: -100,
      tipo: 'uscita',
      conto: 'Revolut',
      categorie: '',
    );
    expect(() => archivio.eliminaMovimento(importato), throwsStateError);
    expect(
      () => archivio.creaMovimento(accountId: mio, entrata: false, importoCent: 0, data: giorno, descrizione: 'x'),
      throwsArgumentError,
    );
  });

  test('dividere un movimento su più categorie e cambiare più movimenti insieme', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Personale',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final cibo = idCategoria('spesa.alimentari.supermercato.supermercato');
    final casa = idCategoria('spesa.shopping.acquisti.casa');
    final dicembre = DateTime(2026, 12, 3);
    for (final (d, euro) in [('Esselunga', 8000), ('Bar', 300), ('Pizzeria', 2500)]) {
      await archivio.creaMovimento(accountId: conto, entrata: false, importoCent: euro, data: dicembre, descrizione: d);
    }
    var elenco = await archivio.movimenti().first;
    final spesa = elenco.firstWhere((m) => m.descrizione == 'Esselunga');

    await archivio.dividiMovimento(spesa, [
      (categoryId: cibo, importoCent: -6000),
      (categoryId: casa, importoCent: -2000),
    ]);
    expect((await archivio.righeDi(spesa.id)).map((r) => r.importoCent), [-6000, -2000]);
    final perCategoria = await archivio.spesePerCategoria(DateTime(2026, 12)).first;
    expect(perCategoria[cibo], 6000);
    expect(perCategoria[casa], 2000);
    expect(
      () => archivio.dividiMovimento(spesa, [(categoryId: cibo, importoCent: -1000)]),
      throwsArgumentError,
      reason: 'la somma deve tornare',
    );
    expect(
      () => archivio.dividiMovimento(spesa, [
        (categoryId: cibo, importoCent: -9000),
        (categoryId: casa, importoCent: 1000),
      ]),
      throwsArgumentError,
      reason: 'segni diversi',
    );

    // categoria a piu' movimenti: quello diviso viene saltato
    elenco = await archivio.movimenti().first;
    final n = await archivio.assegnaCategoriaATutti(elenco, cibo);
    expect(n, 2);
    elenco = await archivio.movimenti().first;
    expect(elenco.firstWhere((m) => m.descrizione == 'Bar').categoryId, cibo);
    expect(elenco.firstWhere((m) => m.descrizione == 'Esselunga').numeroSplit, 2);
    final giri = await archivio.segnaTrasferimentoATutti(
      elenco.where((m) => m.descrizione != 'Esselunga'),
      trasferimento: true,
    );
    expect(giri, 2);
    expect((await archivio.movimenti().first).where((m) => m.giroconto), hasLength(2));
  });

  test('conti: modifica, archivio, ordine ed eliminazione solo senza movimenti', () async {
    final personale = await spazioPersonale();
    final a = await archivio.creaConto(
      spaceId: personale,
      nome: 'A',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final b = await archivio.creaConto(
      spaceId: personale,
      nome: 'B',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final c = await archivio.creaConto(
      spaceId: personale,
      nome: 'C',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    await archivio.creaMovimento(
      accountId: a,
      entrata: false,
      importoCent: 100,
      data: DateTime(2026, 12, 1),
      descrizione: 'x',
    );

    await archivio.modificaConto(
      a,
      nome: 'Revolut',
      tipo: 'corrente',
      istituto: 'Revolut',
      saldoInizialeCent: 10000,
      dataSaldoIniziale: DateTime(2026, 11, 1),
    );
    final dati = await archivio.datiConto(a);
    expect(
      (dati.nome, dati.saldoInizialeCent, dati.dataSaldoIniziale, dati.movimenti),
      ('Revolut', 10000, DateTime(2026, 11, 1), 1),
    );
    expect((await archivio.conti().first).firstWhere((x) => x.id == a).saldoCent, 9900);

    // all'inizio in ordine di nome: B, C, Revolut
    await archivio.spostaConto(c, su: true);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'B', 'Revolut']);
    await archivio.spostaConto(c, su: true);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'B', 'Revolut'], reason: 'gia\' primo');
    await archivio.spostaConto(a, su: true);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'Revolut', 'B']);

    await archivio.archiviaConto(b, archiviato: true);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'Revolut']);
    expect((await archivio.contiArchiviati().first).single.nome, 'B');
    await archivio.archiviaConto(b, archiviato: false);
    expect(await archivio.contiArchiviati().first, isEmpty);

    expect(() => archivio.eliminaConto(a), throwsStateError);
    await archivio.eliminaConto(b);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'Revolut']);
  });

  test('etichette: nomi senza doppioni, sui movimenti, rinomina che unisce, eliminazione', () async {
    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );
    await inviaModifiche(db, ScrittoreFinto());
    final movimenti = await archivio.movimenti().first;
    final pizza = movimenti.firstWhere((m) => m.descrizione == 'Pizzeria Esempio');
    final bar = movimenti.firstWhere((m) => m.descrizione == 'Bar Centrale');
    final e = archivio.etichette;

    final vacanza = await e.trovaOCrea(personale, '  Vacanza   Sicilia ');
    expect(vacanza.nome, 'Vacanza Sicilia');
    expect((await e.trovaOCrea(personale, 'vacanza sicilia')).id, vacanza.id);
    await e.aggiungi(transactionId: pizza.id, etichetta: vacanza);
    await e.aggiungi(transactionId: pizza.id, etichetta: vacanza); // gia' presente: niente doppioni
    await e.aggiungi(transactionId: bar.id, etichetta: vacanza);
    final cene = await e.trovaOCrea(personale, 'Cene');
    await e.aggiungi(transactionId: pizza.id, etichetta: cene);

    expect((await e.diMovimento(pizza.id).first).map((x) => x.nome), ['Cene', 'Vacanza Sicilia']);
    var aggiornati = {for (final m in await archivio.movimenti().first) m.id: m};
    expect(aggiornati[pizza.id]!.etichette, ['Cene', 'Vacanza Sicilia']);
    expect(aggiornati[bar.id]!.etichette, ['Vacanza Sicilia']);

    // al server vanno etichette e collegamenti
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori['tags'], hasLength(2));
    expect(scrittore.valori['transaction_tags'], hasLength(3));
    expect(scrittore.valori['transaction_tags']!.every((v) => v['space_id'] == personale), isTrue);

    // togliere da un movimento
    await e.togli(transactionId: bar.id, tagId: vacanza.id);
    expect(await e.diMovimento(bar.id).first, isEmpty);

    // rinominare "Cene" in "vacanza sicilia" unisce le due etichette
    await e.rinomina(cene, 'vacanza sicilia');
    expect((await e.elenco(spaceId: personale).first).map((x) => x.nome), ['Vacanza Sicilia']);
    expect((await e.diMovimento(pizza.id).first).map((x) => x.id), [vacanza.id]);

    await e.elimina(vacanza.id);
    expect(await e.elenco().first, isEmpty);
    aggiornati = {for (final m in await archivio.movimenti().first) m.id: m};
    expect(aggiornati[pizza.id]!.etichette, isEmpty);
  });

  test('ricerca avanzata: periodo, importo, tipo, conto, categoria con le sottocategorie, etichetta', () {
    final albero = AlberoCategorie([
      Categoria(id: 'casa', parentId: null, livello: 1, tipo: 'spesa', nome: 'Casa'),
      Categoria(id: 'utenze', parentId: 'casa', livello: 2, tipo: 'spesa', nome: 'Utenze'),
      Categoria(id: 'gas', parentId: 'utenze', livello: 3, tipo: 'spesa', nome: 'Gas'),
      Categoria(id: 'cibo', parentId: null, livello: 1, tipo: 'spesa', nome: 'Cibo'),
    ]);
    VoceMovimento voce(
      String id,
      DateTime data,
      int importo, {
      String tipo = 'uscita',
      String conto = 'a',
      List<String> categorie = const [],
      List<String> etichette = const [],
      int scontrini = 0,
      String descrizione = '',
    }) => VoceMovimento(
      id: id,
      data: data,
      descrizione: descrizione,
      importoCent: importo,
      tipo: tipo,
      conto: 'Conto $conto',
      categorie: '',
      accountId: conto,
      categoryId: categorie.length == 1 ? categorie.single : null,
      categoryIds: categorie,
      etichette: etichette,
      numeroScontrini: scontrini,
    );
    final tutti = [
      voce('gas', DateTime(2026, 11, 10), -6000, categorie: ['gas'], scontrini: 1, descrizione: 'Bolletta gas'),
      voce('pizza', DateTime(2026, 11, 22), -1850, categorie: ['cibo'], etichette: ['Vacanza Sicilia']),
      voce('stipendio', DateTime(2026, 12, 1), 180000, tipo: 'entrata', conto: 'b'),
      voce('giro', DateTime(2026, 12, 2), -50000, tipo: 'giroconto'),
      voce('rimborso', DateTime(2026, 12, 3), 799, tipo: 'rimborso', categorie: ['cibo']),
    ];
    List<String> trova(FiltroMovimenti f) => [
      for (final m in tutti)
        if (f.corrisponde(m, albero: albero)) m.id,
    ];

    expect(trova(const FiltroMovimenti()), hasLength(5));
    expect(const FiltroMovimenti().vuoto, isTrue);
    expect(trova(FiltroMovimenti(dal: DateTime(2026, 11, 22), al: DateTime(2026, 12, 1))), ['pizza', 'stipendio']);
    expect(trova(const FiltroMovimenti(minimoCent: 1000, massimoCent: 6000)), ['gas', 'pizza']);
    expect(trova(const FiltroMovimenti(tipo: TipoCercato.uscite)), ['gas', 'pizza']);
    expect(trova(const FiltroMovimenti(tipo: TipoCercato.entrate)), ['stipendio', 'rimborso']);
    expect(trova(const FiltroMovimenti(tipo: TipoCercato.giroconti)), ['giro']);
    expect(trova(const FiltroMovimenti(accountId: 'b')), ['stipendio']);
    // "Casa" comprende Utenze > Gas
    expect(trova(const FiltroMovimenti(categoryId: 'casa')), ['gas']);
    expect(trova(const FiltroMovimenti(categoryId: 'cibo')), ['pizza', 'rimborso']);
    expect(trova(const FiltroMovimenti(etichetta: 'vacanza sicilia')), ['pizza']);
    expect(trova(const FiltroMovimenti(soloConScontrino: true)), ['gas']);
    expect(trova(const FiltroMovimenti(testo: 'sicilia')), ['pizza']);
    expect(trova(const FiltroMovimenti(testo: 'bolletta')), ['gas']);
    expect(trova(const FiltroMovimenti(testo: '18,50')), ['pizza']);

    final f = const FiltroMovimenti(categoryId: 'cibo', minimoCent: 100, testo: 'x');
    expect(f.avanzati, 2);
    expect(f.copia(categoryId: null).categoryId, isNull);
    expect(f.copia(categoryId: null).minimoCent, 100);
    expect(f.senzaAvanzati().avanzati, 0);
    expect(f.senzaAvanzati().testo, 'x');

    // totali come nel cruscotto: giroconti esclusi, rimborsi sottratti
    final totali = TotaliRicerca(tutti);
    expect(totali.numero, 5);
    expect(totali.usciteCent, 6000 + 1850 - 799);
    expect(totali.entrateCent, 180000);
  });

  test('scontrini: file sul dispositivo, invio in coda, download, eliminazione', () async {
    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );
    await inviaModifiche(db, ScrittoreFinto());
    final pizza = (await archivio.movimenti().first).firstWhere((m) => m.descrizione == 'Pizzeria Esempio');
    final remoto = StorageFinto()..errore = const SocketException('rete assente');
    final scontrini = ArchivioScontrini(db, cartella: Directory('${cartella.path}/scontrini'), remoto: remoto);
    final foto = Uint8List.fromList(List.generate(2000, (i) => i % 256));

    // formati non accettati
    await expectLater(
      scontrini.aggiungi(spaceId: personale, transactionId: pizza.id, byte: foto, estensione: 'exe'),
      throwsArgumentError,
    );
    await expectLater(
      scontrini.aggiungi(
        spaceId: personale,
        transactionId: pizza.id,
        byte: Uint8List(maxByteScontrino + 1),
        estensione: 'jpg',
      ),
      throwsArgumentError,
    );

    // senza rete il file resta sul dispositivo, in coda
    final s = await scontrini.aggiungi(spaceId: personale, transactionId: pizza.id, byte: foto, estensione: 'JPEG');
    await scontrini.invia();
    expect(s.percorso, '$personale/${pizza.id}/${s.id}.jpg');
    expect(s.mime, 'image/jpeg');
    expect(remoto.file, isEmpty);
    expect(scontrini.errore.value, contains('rete assente'));
    expect(await scontrini.inCoda().first, 1);
    var elenco = await scontrini.diMovimento(pizza.id).first;
    expect(elenco.single.daInviare, isTrue);
    expect(await (await scontrini.file(elenco.single))!.readAsBytes(), foto);
    expect((await archivio.movimenti().first).firstWhere((m) => m.id == pizza.id).numeroScontrini, 1);

    // la riga va al server con la sincronizzazione; la coda dei file resta solo qui
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori.keys, ['attachments']);
    expect(scrittore.valori['attachments']!.single['percorso'], s.percorso);
    expect(scrittore.valori['attachments']!.single['dimensione_byte'], foto.length);

    // torna la rete
    remoto.errore = null;
    await scontrini.invia();
    expect(remoto.file[s.percorso], foto);
    expect(await scontrini.inCoda().first, 0);
    expect(scontrini.errore.value, isNull);
    elenco = await scontrini.diMovimento(pizza.id).first;
    expect(elenco.single.daInviare, isFalse);

    // su un altro dispositivo il file manca e viene scaricato
    final altro = ArchivioScontrini(db, cartella: Directory('${cartella.path}/altro'), remoto: remoto);
    final scaricato = await altro.file(elenco.single);
    expect(scaricato!.path, startsWith('${cartella.path}/altro'));
    expect(await scaricato.readAsBytes(), foto);

    // eliminazione: via dal movimento, dal dispositivo e dal server
    await scontrini.elimina(elenco.single);
    await scontrini.invia();
    expect(await scontrini.diMovimento(pizza.id).first, isEmpty);
    expect(remoto.file, isEmpty);
    expect(File('${cartella.path}/scontrini/${s.percorso}').existsSync(), isFalse);
    expect((await archivio.movimenti().first).firstWhere((m) => m.id == pizza.id).numeroScontrini, 0);
  });

  test('ricerche salvate: tutti i filtri tornano uguali, stesso nome sostituisce, eliminazione', () async {
    final filtri = ArchivioFiltri(archivio);
    expect(await filtri.salvati().first, isEmpty);
    final f = FiltroMovimenti(
      testo: 'benzina',
      dal: DateTime(2026, 1, 1),
      al: DateTime(2026, 12, 31),
      minimoCent: 1000,
      massimoCent: 20000,
      tipo: TipoCercato.uscite,
      accountId: 'conto',
      categoryId: 'cat',
      etichetta: 'Auto',
      soloConScontrino: true,
      soloDaCategorizzare: true,
    );
    await filtri.salva('Auto', f);
    await filtri.salva('Vuota', const FiltroMovimenti(tipo: TipoCercato.giroconti));
    var salvati = await filtri.salvati().first;
    expect(salvati.map((x) => x.nome), ['Auto', 'Vuota']);
    expect(jsonEncode(salvati.first.filtro.comeJson()), jsonEncode(f.comeJson()));
    expect(salvati.first.filtro.dal, DateTime(2026, 1, 1));
    expect(salvati.first.filtro.tipo, TipoCercato.uscite);
    expect(salvati.last.filtro.comeJson(), {'tipo': 'giroconti'});

    await filtri.salva(' auto ', const FiltroMovimenti(testo: 'gasolio'));
    salvati = await filtri.salvati().first;
    expect(salvati.map((x) => x.nome), ['Vuota', 'auto']);
    expect(salvati.last.filtro.testo, 'gasolio');
    await expectLater(filtri.salva('  ', f), throwsArgumentError);

    await filtri.elimina('Vuota');
    expect((await filtri.salvati().first).map((x) => x.nome), ['auto']);
  });
  test('due correzioni del saldo nello stesso giorno diventano una sola, e spariscono se si annullano', () async {
    final personale = await spazioPersonale();
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 1000000,
      dataSaldoIniziale: DateTime(2026, 11, 1),
    );
    const testo = ArchivioInteressiDeposito.descrizioneAllineamento;
    final giorno = DateTime(2026, 12, 9);
    Future<List<Map<String, Object?>>> correzioni() => db.getAll(
      'SELECT id, importo_cent, deleted_at FROM transactions WHERE account_id = ? AND descrizione = ?',
      [deposito, testo],
    );

    // la banca dice 13.500 € in piu': un bonifico non ancora registrato
    final prima = await archivio.aggiornaValore(deposito, valoreCent: 2350000, data: giorno, descrizione: testo);
    expect((await correzioni()).single['importo_cent'], 1350000);
    // si registra il bonifico vero e si riallinea: la correzione si annulla invece di raddoppiare
    await archivio.creaMovimento(
      accountId: deposito,
      entrata: true,
      importoCent: 1350000,
      data: giorno,
      descrizione: 'Bonifico',
    );
    final seconda = await archivio.aggiornaValore(deposito, valoreCent: 2350000, data: giorno, descrizione: testo);
    expect(seconda, prima);
    expect((await correzioni()).single['deleted_at'], isNotNull);
    expect((await archivio.conti().first).single.saldoCent, 2350000);

    // due ritocchi piccoli lo stesso giorno: una riga sola con la somma
    final terza = await archivio.aggiornaValore(deposito, valoreCent: 2350500, data: giorno, descrizione: testo);
    expect(terza, isNot(prima));
    final quarta = await archivio.aggiornaValore(deposito, valoreCent: 2351000, data: giorno, descrizione: testo);
    expect(quarta, terza);
    final vive = (await correzioni()).where((r) => r['deleted_at'] == null).toList();
    expect(vive.single['importo_cent'], 1000);
    // un altro giorno e' un'altra correzione
    final domani = await archivio.aggiornaValore(
      deposito,
      valoreCent: 2351500,
      data: DateTime(2026, 12, 10),
      descrizione: testo,
    );
    expect(domani, isNot(terza));
  });

  test('una scadenza con categoria di entrata resta un\'entrata anche se salvata col meno', () async {
    final personale = await spazioPersonale();
    const chiave = 'entrata.lavoro.mensilita_bonus.tredicesima';
    await db.execute(
      'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, NULL, 1, ?, ?, ?)',
      [idCategoria(chiave), 'entrata', 'Tredicesima', chiave],
    );
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'altro',
      nome: 'Tredicesima',
      importoCent: -150000,
      importoStimato: false,
      frequenza: Frequenza.annuale,
      inizio: DateTime(2026, 12, 16),
      accountId: conto,
      categoryId: idCategoria(chiave),
      testo: 'tredicesima',
    );
    final t = (await archivio.scadenze.scadenze().first).single;
    expect(t.entrata, isTrue);
    expect(t.importoCent, 150000);
  });
}
