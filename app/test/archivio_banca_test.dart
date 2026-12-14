import 'aiuti/tutto_archivio.dart';

void main() {
  preparaBanco();

  test('banca: movimenti nuovi, saldo allineato, giroconti col cointestato, niente doppioni', () async {
    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut personale',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    var adesso = DateTime(2026, 12, 8, 10);
    final ponte = PonteFinto(orologio: () => adesso)
      ..transazioni = [
        transazione(ref: 't1', importo: '12.50', data: '2026-12-05', controparte: 'Esselunga', info: 'Esselunga'),
        transazione(
          ref: 't2',
          importo: '1500.00',
          data: '2026-12-01',
          uscita: false,
          controparte: 'AZIENDA ESEMPIO SPA',
        ),
        transazione(ref: 't3', importo: '500.00', data: '2026-12-02', controparte: 'MARIO ROSSI & ANNA BIANCHI'),
        transazione(ref: 't4', importo: '3.00', data: '2026-12-08', stato: 'PDNG', controparte: 'Bar'),
      ]
      ..saldi = [
        {
          'balance_type': 'CLBD',
          'balance_amount': {'amount': '2000.00', 'currency': 'EUR'},
        },
      ];
    final c = (await ponte.collega(accountId: mio, banca: 'Revolut')).id;
    ponte.consenso(c);
    final banca = SincronizzatoreBanca(archivio, ponte, orologio: () => adesso);

    final primo = await banca.aggiornaTutti();
    expect(primo, hasLength(1));
    expect(primo.single.errore, isNull);
    final salvati = primo.single.salvataggio!;
    expect((salvati.importati, salvati.inAttesa, salvati.saldiImpostati), (3, 1, 1));
    // conto vuoto: si leggono gli ultimi 89 giorni
    expect(ponte.richiesteDal.single, DateTime(2026, 9, 10));
    // saldo dell'app = saldo contabile della banca meno il caffe' in attesa, gia' scalato come su Revolut
    expect((await archivio.conti().first).single.saldoCent, 199700);
    expect(primo.single.saldo!.corrisponde, isTrue);
    final movimenti = await archivio.movimenti().first;
    expect(movimenti.firstWhere((m) => m.importoCent == -50000).tipo, 'giroconto');
    expect(movimenti.firstWhere((m) => m.importoCent == 150000).tipo, 'entrata');
    final lotto = await db.get('SELECT formato, nome_file FROM import_batches');
    expect((lotto['formato'], lotto['nome_file']), ('psd2', 'Collegamento Revolut'));
    expect(banca.collegamenti.value!.single.ultimoAggiornamento, adesso);
    // il movimento non ancora contabilizzato e' un movimento vero, segnato "in attesa"
    expect(movimenti.where((m) => m.inAttesa).map((m) => (m.descrizione, m.importoCent, m.conto)), [
      ('Bar', -300, 'Revolut personale'),
    ]);

    // riaprendo l'app subito dopo non si richiama la banca
    expect(await banca.aggiornaTutti(), isEmpty);
    expect(ponte.richiesteDal, hasLength(1));

    // piu' tardi: si rilegge da 10 giorni prima dell'ultimo aggiornamento, senza doppioni
    adesso = DateTime(2026, 12, 8, 16);
    ponte.transazioni = [
      ...ponte.transazioni,
      transazione(ref: 't5', importo: '40.00', data: '2026-12-08', controparte: 'Farmacia'),
    ];
    ponte.transazioni.removeWhere((t) => t['status'] == 'PDNG');
    // la banca ha registrato la farmacia: anche il suo saldo scende di 40
    ponte.saldi = [
      {
        'balance_type': 'CLBD',
        'balance_amount': {'amount': '1960.00', 'currency': 'EUR'},
      },
    ];
    final secondo = await banca.aggiornaTutti();
    expect(
      (await archivio.movimenti().first).where((m) => m.inAttesa),
      isEmpty,
      reason: 'il caffe\' in attesa e\' sparito senza essere contabilizzato: tolto',
    );
    expect(ponte.richiesteDal.last, DateTime(2026, 11, 28));
    final s2 = secondo.single.salvataggio!;
    expect((s2.importati, s2.saldiImpostati, s2.rientrati, s2.giaPresenti), (1, 0, 1, 3));
    expect((await archivio.conti().first).single.saldoCent, 196000);

    // consenso scaduto: l'errore arriva all'utente, i dati restano
    ponte.errore = const ErroreBanca('Il consenso della banca è scaduto', stato: 409);
    final scaduto = await banca.aggiornaTutti(forza: true);
    expect(scaduto.single.errore!.daRicollegare, isTrue);
    expect(banca.esiti.value[c]!.errore, isNotNull);
    expect(await archivio.movimenti().first, hasLength(4));
  });

  test('banca: le voci in attesa scalano subito come su Revolut, poi diventano definitive o rientrano', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Cointestato',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    var adesso = DateTime(2026, 12, 11, 10);
    // la banca da' solo il disponibile (ITAV): 200, con un pagamento da 131 ancora in attesa gia' tolto
    Map<String, dynamic> disponibile(String importo) => {
      'balance_type': 'ITAV',
      'balance_amount': {'amount': importo, 'currency': 'EUR'},
    };
    final stipendio = transazione(
      ref: 'a1',
      importo: '1500.00',
      data: '2026-12-01',
      uscita: false,
      controparte: 'DITTA ESEMPIO',
    );
    final ponte = PonteFinto(orologio: () => adesso)
      ..transazioni = [
        stipendio,
        transazione(ref: 'a2', importo: '131.00', data: '2026-12-11', stato: 'PDNG', controparte: 'Negozio online'),
      ]
      ..saldi = [disponibile('200.00')];
    final c = (await ponte.collega(accountId: conto, banca: 'Revolut')).id;
    ponte.consenso(c);
    final banca = SincronizzatoreBanca(archivio, ponte, orologio: () => adesso);
    Future<int> saldo() async => (await archivio.conti().first).single.saldoCent;
    Future<List<VoceMovimento>> elenco() => archivio.movimenti().first;
    Future<Iterable<VoceMovimento>> correzioni() async =>
        (await elenco()).where((m) => m.descrizione == descrizioneAllineamentoBanca);

    final primo = (await banca.aggiornaTutti()).single;
    expect(primo.errore, isNull);
    expect((primo.salvataggio!.importati, primo.salvataggio!.inAttesa), (1, 1));
    // come sulla carta: il pagamento in attesa e' gia' scalato
    expect(await saldo(), 20000);
    final negozio = (await elenco()).singleWhere((m) => m.inAttesa);
    expect(
      (negozio.descrizione, negozio.importoCent, negozio.data),
      ('Negozio online', -13100, DateTime(2026, 12, 11)),
    );
    final s = primo.saldo!;
    expect(
      (s.saldoCent, s.tipo, s.inAttesaCent, s.attesoCent, s.appCent, s.allineatoCent),
      (20000, 'ITAV', -13100, 20000, 20000, null),
    );
    expect(s.corrisponde, isTrue);
    expect(await archivio.consigli.saldiBancaDiversi(), isEmpty);
    // la categoria data mentre e' in attesa resta quando diventa definitivo
    final casa = idCategoria('spesa.casa.arredamento');
    await archivio.assegnaCategoria(negozio, casa);
    // rileggendo subito non si crea un doppione
    final ripetuto = (await banca.aggiornaTutti(forza: true)).single.salvataggio!;
    expect((ripetuto.importati, ripetuto.inAttesa, ripetuto.giaPresenti), (0, 0, 1));
    expect(await saldo(), 20000);

    // la banca contabilizza il pagamento: stesso movimento, non piu' in attesa, saldo invariato
    adesso = DateTime(2026, 12, 12, 10);
    ponte.transazioni = [
      stipendio,
      transazione(ref: 'a2', importo: '131.00', data: '2026-12-12', controparte: 'Negozio online'),
    ];
    final secondo = (await banca.aggiornaTutti()).single;
    expect((secondo.salvataggio!.importati, secondo.salvataggio!.confermati), (0, 1));
    expect(await saldo(), 20000);
    final confermato = (await elenco()).singleWhere((m) => m.descrizione == 'Negozio online');
    expect(
      (confermato.id, confermato.inAttesa, confermato.data, confermato.categoryId),
      (negozio.id, false, DateTime(2026, 12, 12), casa),
    );
    expect(secondo.saldo!.allineatoCent, isNull);
    expect(await correzioni(), isEmpty);

    // un pagamento va in attesa: scende subito...
    adesso = DateTime(2026, 12, 13, 10);
    ponte.transazioni = [
      ...ponte.transazioni,
      transazione(ref: 'a3', importo: '20.00', data: '2026-12-13', stato: 'PDNG', controparte: 'Bar'),
    ];
    ponte.saldi = [disponibile('180.00')];
    await banca.aggiornaTutti(forza: true);
    expect(await saldo(), 18000);
    // ... e non va a buon fine: sparisce e i soldi rientrano
    adesso = DateTime(2026, 12, 14, 10);
    ponte.transazioni.removeWhere((t) => t['entry_reference'] == 'a3');
    ponte.saldi = [disponibile('200.00')];
    final rientro = (await banca.aggiornaTutti(forza: true)).single;
    expect(rientro.salvataggio!.rientrati, 1);
    expect(await saldo(), 20000);
    expect((await elenco()).where((m) => m.descrizione == 'Bar'), isEmpty);
    expect(await correzioni(), isEmpty);

    // la banca contabilizza con un altro riferimento e un importo un po' diverso (cambio valuta)
    adesso = DateTime(2026, 12, 15, 10);
    ponte.transazioni = [
      ...ponte.transazioni,
      transazione(ref: 'h-attesa', importo: '50.00', data: '2026-12-15', stato: 'PDNG', controparte: 'Hotel'),
    ];
    ponte.saldi = [disponibile('150.00')];
    await banca.aggiornaTutti(forza: true);
    final hotel = (await elenco()).singleWhere((m) => m.inAttesa);
    expect(await saldo(), 15000);
    adesso = DateTime(2026, 12, 17, 10);
    ponte.transazioni = [
      ...ponte.transazioni.where((t) => t['entry_reference'] != 'h-attesa'),
      transazione(ref: 'h-fine', importo: '52.00', data: '2026-12-17', controparte: 'Hotel'),
    ];
    ponte.saldi = [disponibile('148.00')];
    final cambio = (await banca.aggiornaTutti(forza: true)).single.salvataggio!;
    expect((cambio.importati, cambio.confermati, cambio.rientrati), (0, 1, 0));
    final hotelFinale = (await elenco()).singleWhere((m) => m.descrizione == 'Hotel');
    expect((hotelFinale.id, hotelFinale.importoCent, hotelFinale.inAttesa), (hotel.id, -5200, false));
    expect(await saldo(), 14800);
    expect(await correzioni(), isEmpty);

    // un saldo che non torna: l'app si allinea da sola con una correzione visibile
    adesso = DateTime(2026, 12, 18, 10);
    ponte.saldi = [disponibile('160.00')];
    final terzo = (await banca.aggiornaTutti(forza: true)).single;
    expect(terzo.saldo!.allineatoCent, 1200);
    expect(await saldo(), 16000);
    final correzione = (await correzioni()).single;
    expect((correzione.importoCent, correzione.tipo, correzione.data), (1200, 'giroconto', DateTime(2026, 12, 18)));

    // un movimento a mano dopo la lettura: la differenza si segnala e si allinea con un tocco
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 1000,
      data: adesso,
      descrizione: 'Spesa a mano',
    );
    expect(await saldo(), 15000);
    final consiglio = (await archivio.consigli.saldiBancaDiversi()).single;
    expect(consiglio.azione, AzioneConsiglio.apriBanca);
    expect(consiglio.titolo, 'Il saldo di Cointestato non corrisponde alla banca');
    expect(consiglio.testo, contains('mancano 10,00 €'));
    expect((await archivio.consigli.calcola()).first.tipo, 'saldo_banca');
    expect(await archivio.saldiBanca.allinea(conto, oggi: adesso), 1000);
    expect(await saldo(), 16000);
    expect((await archivio.saldiBanca.di(conto))!.corrisponde, isTrue);
    expect(await archivio.consigli.saldiBancaDiversi(), isEmpty);
    expect(await archivio.saldiBanca.allinea(conto, oggi: adesso), isNull);

    // scollegando, le voci in attesa restano come movimenti normali e la lettura si dimentica
    ponte.transazioni = [
      ...ponte.transazioni,
      transazione(ref: 'a9', importo: '5.00', data: '2026-12-18', stato: 'PDNG', controparte: 'Edicola'),
    ];
    ponte.saldi = [disponibile('155.00')];
    await banca.aggiornaTutti(forza: true);
    expect((await elenco()).where((m) => m.inAttesa), hasLength(1));
    await archivio.confermaInAttesa(conto);
    await archivio.saldiBanca.dimentica(conto);
    expect((await elenco()).where((m) => m.inAttesa), isEmpty);
    expect(await saldo(), 15500);
    expect(await archivio.saldiBanca.elenco(), isEmpty);
  });

  test('banca: sostituisce l\'estratto conto e passa categorie, etichette e scontrini', () async {
    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut personale',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );
    final daEstratto = await archivio.movimenti().first;
    expect(daEstratto, hasLength(12));

    // ritocchi fatti a mano sui movimenti dell'estratto
    final google = daEstratto.firstWhere((m) => m.importoCent == -799);
    const categoriaScelta = 'cccccccc-0000-0000-0000-000000000001';
    await db.execute('UPDATE transaction_splits SET category_id = ? WHERE transaction_id = ?', [
      categoriaScelta,
      google.id,
    ]);
    await db.execute(
      "INSERT INTO attachments (id, space_id, transaction_id, percorso, mime) VALUES ('allegato-1', ?, ?, 'x.jpg', 'image/jpeg')",
      [personale, google.id],
    );
    final pizzeria = daEstratto.firstWhere((m) => m.importoCent == -1850);
    await archivio.etichette.aggiungi(
      transactionId: pizzeria.id,
      etichetta: await archivio.etichette.trovaOCrea(personale, 'cena'),
    );

    // la banca da' gli ultimi 89 giorni: dall'8 novembre
    final adesso = DateTime(2027, 2, 5, 10);
    final ponte = PonteFinto(orologio: () => adesso)
      ..transazioni = [
        transazione(ref: 'g', importo: '7.99', data: '2026-11-13', controparte: 'Google'),
        transazione(ref: 'r', importo: '7.99', data: '2026-11-18', uscita: false, controparte: 'Google Play'),
        transazione(ref: 'p1', importo: '18.50', data: '2026-11-23', controparte: 'Pizzeria Esempio'),
        transazione(ref: 'p2', importo: '18.50', data: '2026-11-23', controparte: 'Pizzeria Esempio'),
        transazione(ref: 'f', importo: '40.00', data: '2027-01-10', controparte: 'Farmacia'),
      ]
      ..saldi = [
        {
          'balance_type': 'CLBD',
          'balance_amount': {'amount': '150.00', 'currency': 'EUR'},
        },
      ];
    ponte.consenso((await ponte.collega(accountId: mio, banca: 'Revolut')).id);
    final banca = SincronizzatoreBanca(archivio, ponte, orologio: () => adesso);
    final c = (await banca.ricarica()).single;
    expect(banca.inizioStorico, DateTime(2026, 11, 8));
    expect(await archivio.movimentiDaEstratto(dal: banca.inizioStorico).first, {mio: (tutti: 12, recenti: 4)});

    // solo il periodo che la banca copre
    final primo = await banca.sostituisciEstratto(c, tutto: false);
    expect((primo.tolti, primo.abbinati, primo.salvataggio.importati), (4, 4, 5));
    expect(primo.saldoAllineato, isTrue);
    expect(await archivio.movimenti().first, hasLength(13));
    expect((await archivio.conti().first).single.saldoCent, 15000);
    expect(await archivio.movimentiDaEstratto(dal: banca.inizioStorico).first, {mio: (tutti: 8, recenti: 0)});
    final googleBanca = await db.get(
      "SELECT t.id FROM transactions t JOIN import_batches b ON b.id = t.import_batch_id "
      "WHERE b.formato = 'psd2' AND t.importo_cent = -799 AND t.deleted_at IS NULL",
    );
    final categoria = await db.get(
      'SELECT category_id FROM transaction_splits WHERE transaction_id = ? AND deleted_at IS NULL',
      [googleBanca['id']],
    );
    expect(categoria['category_id'], categoriaScelta);
    expect(
      (await db.get("SELECT transaction_id FROM attachments WHERE id = 'allegato-1'"))['transaction_id'],
      googleBanca['id'],
    );
    final conEtichetta = await db.getAll(
      'SELECT t.import_hash FROM transaction_tags x JOIN transactions t ON t.id = x.transaction_id '
      'WHERE t.deleted_at IS NULL',
    );
    expect(conEtichetta, hasLength(1));
    final pizzerieBanca = (await archivio.movimenti().first).where((m) => m.importoCent == -1850);
    expect(pizzerieBanca.map((m) => m.etichette.length).toList()..sort(), [0, 1]);
    // le righe dell'estratto tolte restano solo come cancellate
    expect((await db.get('SELECT deleted_at FROM transactions WHERE id = ?', [google.id]))['deleted_at'], isNotNull);

    // poi tutto l'estratto: restano solo i movimenti della banca
    final secondo = await banca.sostituisciEstratto((await banca.ricarica()).single, tutto: true);
    expect((secondo.tolti, secondo.abbinati, secondo.salvataggio.importati), (8, 0, 0));
    expect(secondo.salvataggio.giaPresenti, 5);
    expect(await archivio.movimenti().first, hasLength(5));
    expect((await archivio.conti().first).single.saldoCent, 15000);
    expect(
      (await db.get('SELECT data_saldo_iniziale FROM accounts WHERE id = ?', [mio]))['data_saldo_iniziale'],
      '2026-11-13',
    );
    expect(await archivio.movimentiDaEstratto(dal: banca.inizioStorico).first, isEmpty);
  });

  test('banca: i prelievi al bancomat vanno nei Contanti dello stesso spazio', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final contanti = await archivio.creaConto(
      spaceId: personale,
      nome: 'Contanti',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    final esito = leggiMovimentiBanca([
      {
        'entry_reference': 'ATM1',
        'transaction_amount': {'currency': 'EUR', 'amount': '50.00'},
        'credit_debit_indicator': 'DBIT',
        'status': 'BOOK',
        'booking_date': '2026-12-04',
        'remittance_information': ['Prelievo contanti ATM Roma'],
      },
    ]);
    final r = await archivio.importaDaBanca(esito: esito, accountId: conto, nomeBanca: 'Revolut');
    expect(r.importati, 1);
    final saldi = {for (final c in await archivio.conti().first) c.id: c.saldoCent};
    expect(saldi[contanti], 5000);
    final totali = await archivio.totaliMese(DateTime(2026, 12)).first;
    expect(totali.usciteCent, 0, reason: 'un prelievo non è una spesa');
    // rileggere la banca non duplica
    final ancora = await archivio.importaDaBanca(esito: esito, accountId: conto, nomeBanca: 'Revolut');
    expect(ancora.importati, 0);
    expect(saldi[contanti], (await archivio.conti().first).firstWhere((c) => c.id == contanti).saldoCent);
  });

  test('banca: prelievo in attesa con le due gambe, e la stessa voce in attesa e contabilizzata', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final contanti = await archivio.creaConto(
      spaceId: personale,
      nome: 'Contanti',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    Map<String, dynamic> prelievo(String ref, String stato) => {
      'entry_reference': ref,
      'transaction_amount': {'currency': 'EUR', 'amount': '50.00'},
      'credit_debit_indicator': 'DBIT',
      'status': stato,
      'booking_date': '2026-12-04',
      'remittance_information': ['Prelievo contanti ATM Roma'],
    };
    Future<Map<String, int>> saldi() async => {for (final c in await archivio.conti().first) c.id: c.saldoCent};
    Future<EsitoSalvataggio> leggi(List<Map<String, dynamic>> t) => archivio.importaDaBanca(
      esito: leggiMovimentiBanca(t),
      inAttesa: leggiMovimentiInAttesa(t),
      accountId: conto,
      nomeBanca: 'Revolut',
    );

    // in attesa: i soldi passano subito ai Contanti
    expect((await leggi([prelievo('P1', 'PDNG')])).inAttesa, 1);
    expect(await saldi(), {conto: -5000, contanti: 5000});
    // il prelievo non va a buon fine: spariscono tutte e due le gambe
    expect((await leggi([])).rientrati, 1);
    expect(await saldi(), {conto: 0, contanti: 0});
    expect(await archivio.movimenti().first, isEmpty);

    // la banca mostra per un momento la stessa voce in attesa e contabilizzata: conta una volta
    await leggi([prelievo('P2', 'PDNG')]);
    final doppia = await leggi([prelievo('P2', 'PDNG'), prelievo('P2', 'BOOK')]);
    expect((doppia.importati, doppia.confermati, doppia.inAttesa), (0, 1, 0));
    expect(await saldi(), {conto: -5000, contanti: 5000});
    expect((await archivio.movimenti().first).where((m) => m.inAttesa), isEmpty);
    expect(await archivio.movimenti().first, hasLength(2));
    final dopo = await leggi([prelievo('P2', 'BOOK')]);
    expect((dopo.importati, dopo.confermati, dopo.rientrati), (0, 0, 0));
    expect(await saldi(), {conto: -5000, contanti: 5000});
  });

  test('banca: togliere i movimenti arrivati da un collegamento che ha letto il conto sbagliato', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final contanti = await archivio.creaConto(
      spaceId: personale,
      nome: 'Contanti',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    final letti = [
      transazione(ref: 'x1', importo: '20.00', data: '2026-12-03', controparte: 'Negozio'),
      {
        'entry_reference': 'x2',
        'transaction_amount': {'currency': 'EUR', 'amount': '50.00'},
        'credit_debit_indicator': 'DBIT',
        'status': 'BOOK',
        'booking_date': '2026-12-04',
        'remittance_information': ['Prelievo contanti ATM Roma'],
      },
      transazione(ref: 'x3', importo: '5.00', data: '2026-12-05', stato: 'PDNG', controparte: 'Bar'),
    ];
    await archivio.importaDaBanca(
      esito: leggiMovimentiBanca(letti),
      inAttesa: leggiMovimentiInAttesa(letti),
      accountId: conto,
      nomeBanca: 'Revolut',
    );
    await archivio.aggiornaValore(
      conto,
      valoreCent: 1000,
      data: DateTime(2026, 12, 6),
      descrizione: descrizioneAllineamentoBanca,
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 300,
      data: DateTime(2026, 12, 6),
      descrizione: 'Spesa a mano',
    );
    expect(await archivio.movimenti().first, hasLength(6));

    // tolti: due contabilizzati, quello in attesa e la correzione (la gamba sui Contanti va con il prelievo)
    expect(await archivio.togliMovimentiBanca(conto), 4);
    final rimasti = await archivio.movimenti().first;
    expect(rimasti.map((m) => m.descrizione), ['Spesa a mano']);
    final saldi = {for (final c in await archivio.conti().first) c.id: c.saldoCent};
    expect((saldi[conto], saldi[contanti]), (-300, 0));
    expect(await archivio.togliMovimentiBanca(conto), 0);
  });
}
