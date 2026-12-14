import 'aiuti/tutto_schermo.dart';

void main() {
  preparaBanco();

  testWidgets('banca: collega, consenso, movimenti salvati', timeout: const Timeout(Duration(seconds: 90)), (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const utente = '11111111-1111-1111-1111-111111111111';
    final archivio = Archivio(db, utenteId: () => utente);
    final conto = (await tester.runAsync(() async {
      await db.execute(
        "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES ('99999999-0000-0000-0000-000000000001', "
        "'Personale', 'personale', ?)",
        [utente],
      );
      return archivio.creaConto(
        spaceId: '99999999-0000-0000-0000-000000000001',
        nome: 'Revolut personale',
        tipo: 'corrente',
        istituto: 'Revolut',
      );
    }))!;
    final ponte = PonteFinto()
      ..erroreElenco = const ErroreBanca('La funzione "banca" non è ancora pubblicata su Supabase.', stato: 503)
      ..transazioni = [
        transazione(ref: 't1', importo: '12.50', data: '2026-12-05', controparte: 'Esselunga'),
        transazione(ref: 't2', importo: '100.00', data: '2026-12-01', uscita: false, controparte: 'Anna'),
      ]
      ..saldi = [
        {
          'balance_type': 'CLBD',
          'balance_amount': {'amount': '500.00', 'currency': 'EUR'},
        },
      ];
    final aperti = <Uri>[];
    final client = SupabaseClient(
      'http://localhost:54321',
      'chiave-di-prova',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await tester.pumpWidget(
      Servizi(
        archivio: archivio,
        sinc: Sincronizzazione(db, client),
        banca: SincronizzatoreBanca(archivio, ponte),
        child: GestioneFondiApp(
          home: CollegamentoBancaPagina(
            apriIndirizzo: (u) async {
              aperti.add(u);
              return true;
            },
          ),
        ),
      ),
    );
    await attendi(tester);

    // server non ancora pronto: lo dice, e non si può collegare
    expect(find.text('Il server non è ancora pronto'), findsOneWidget);
    expect(find.textContaining('non è ancora pubblicata'), findsOneWidget);
    ponte.erroreElenco = null;
    await tester.tap(find.byTooltip('Ricarica'));
    await attendi(tester);
    expect(find.text('Il server non è ancora pronto'), findsNothing);
    expect(find.text('Non collegato'), findsOneWidget);

    // modalità ristretta (uso gratuito): l'avviso, e la richiesta di abilitazione già scritta
    expect(find.textContaining('su richiesta'), findsOneWidget);
    await tester.tap(find.text('Chiedi l\'abilitazione del tuo conto'));
    await attendi(tester);
    expect(find.text('Segnala un problema'), findsOneWidget);
    expect(find.textContaining('Vorrei collegare la mia banca'), findsOneWidget);
    expect(find.textContaining('(scrivi il nome della banca)'), findsOneWidget); // dal bottone in alto
    Navigator.of(tester.element(find.text('Segnala un problema'))).pop();
    await tester.pumpAndSettle();
    await attendi(tester);
    // un collegamento fallito propone la richiesta con banca e conto già scritti
    ponte.elenco.add(
      CollegamentoBanca(
        id: 'c0',
        spaceId: 's',
        accountId: conto,
        banca: 'Banca Esempio',
        stato: 'errore',
        errore: 'account not linked',
      ),
    );
    await tester.tap(find.byTooltip('Ricarica'));
    await attendi(tester);
    expect(find.textContaining('va prima abilitato'), findsOneWidget);
    await tester.tap(find.text('Chiedi l\'abilitazione'));
    await attendi(tester);
    expect(find.textContaining('Banca: Banca Esempio'), findsOneWidget);
    expect(find.textContaining('Conto nell\'app: Revolut personale (personale)'), findsOneWidget);
    Navigator.of(tester.element(find.text('Segnala un problema'))).pop();
    await tester.pumpAndSettle();
    await attendi(tester);
    ponte.elenco.clear();
    // con il contratto di produzione il server dice "aperta": niente avviso né richiesta
    ponte.modalitaAttuale = ModalitaBanca.aperta;
    await tester.tap(find.byTooltip('Ricarica'));
    await attendi(tester);
    expect(find.textContaining('su richiesta'), findsNothing);
    expect(find.text('Chiedi l\'abilitazione del tuo conto'), findsNothing);
    expect(find.text('Non collegato'), findsOneWidget);

    await tester.tap(find.text('Collega'));
    await attendi(tester);
    expect(find.text('Scegli la banca'), findsOneWidget);
    // Revolut in cima all'elenco
    final banche = tester.widgetList<ListTile>(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(ListTile)),
    );
    expect((banche.first.title! as Text).data, 'Revolut');
    await tester.tap(find.text('Revolut'));
    await attendi(tester);
    expect(aperti.single.toString(), 'https://banca.example/consenso/c1');
    expect(find.textContaining('In attesa del consenso'), findsOneWidget);
    expect(ponte.elenco.single.accountId, conto);

    // la banca dà il consenso; tornando all'app i movimenti arrivano da soli
    ponte.consenso('c1');
    await tester.tap(find.byTooltip('Ricarica'));
    for (var i = 0; i < 4 && find.byType(SnackBar).evaluate().isEmpty; i++) {
      await attendi(tester);
    }
    expect(find.textContaining('2 movimenti nuovi'), findsWidgets);
    expect(find.textContaining('Collegato a Revolut'), findsOneWidget);
    expect(find.text('Aggiorna ora'), findsOneWidget);
    final saldo = await leggi(tester, () => archivio.conti().first);
    expect(saldo.single.saldoCent, 50000);
    await aspetta(tester, find.textContaining('Saldo della banca'));
    expect(find.textContaining('Saldo della banca: 500,00 € · uguale nell\'app'), findsOneWidget);
    expect(find.text('Allinea il saldo'), findsNothing);

    // la banca dà il disponibile, con un pagamento in attesa già scalato come su Revolut:
    // nell'app scende subito e il resto della differenza si allinea da solo
    ponte.saldi = [
      {
        'balance_type': 'ITAV',
        'balance_amount': {'amount': '450.00', 'currency': 'EUR'},
      },
    ];
    ponte.transazioni = [
      ...ponte.transazioni,
      transazione(ref: 't9', importo: '30.00', data: '2026-12-06', stato: 'PDNG', controparte: 'Bar'),
    ];
    await tester.tap(find.text('Aggiorna ora'));
    await aspetta(tester, find.textContaining('Saldo della banca: 450,00'));
    expect(find.textContaining('in attesa -30,00 € già contati · uguale nell\'app'), findsOneWidget);
    expect(find.textContaining('1 in attesa (già scalato)'), findsWidgets);
    // 500 - 30 in attesa = 470, la banca dice 450: correzione di -20
    expect(find.textContaining('saldo allineato alla banca (-20,00 €)'), findsWidgets);
    expect((await leggi(tester, () => archivio.conti().first)).single.saldoCent, 45000);
    expect(find.text('Allinea il saldo'), findsNothing);
    // una spesa scritta a mano dopo la lettura: la differenza si vede e "Allinea il saldo" la corregge
    await tester.runAsync(
      () => archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 1000,
        data: DateTime(2026, 12, 6),
        descrizione: 'Spesa a mano',
      ),
    );
    await aspetta(tester, find.text('Allinea il saldo'));
    expect(find.textContaining('mancano 10,00 €'), findsOneWidget);
    await tester.tap(find.text('Allinea il saldo'));
    await aspetta(tester, find.textContaining('correzione di +10,00 €'));
    expect((await leggi(tester, () => archivio.conti().first)).single.saldoCent, 45000);
    await aspettaCheSparisca(tester, find.text('Allinea il saldo'));
    expect(find.text('Allinea il saldo'), findsNothing);

    // scollega togliendo anche i movimenti arrivati dalla banca (conto sbagliato): resta quello a mano
    await tester.tap(find.text('Scollega'));
    await attendi(tester);
    expect(find.textContaining('I movimenti già salvati restano'), findsOneWidget);
    await tester.tap(find.text(etichettaTogliMovimentiBanca));
    await tester.pump();
    expect(find.textContaining('vengono tolti dal conto'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Scollega'));
    await aspetta(tester, find.textContaining('movimenti arrivati dalla banca'));
    await aspetta(tester, find.text('Non collegato'));
    expect(ponte.elenco, isEmpty);
    final rimasti = await leggi(
      tester,
      () => db.getAll('SELECT descrizione FROM transactions WHERE deleted_at IS NULL'),
    );
    expect([for (final r in rimasti) r['descrizione']], ['Spesa a mano']);
    await chiudi(tester);
  });

  testWidgets(
    'banca: la propria applicazione Enable Banking, salvata e rimossa',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      final archivio = Archivio(db, utenteId: () => utente);
      await tester.runAsync(() async {
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES ('99999999-0000-0000-0000-000000000001', "
          "'Personale', 'personale', ?)",
          [utente],
        );
        await archivio.creaConto(spaceId: '99999999-0000-0000-0000-000000000001', nome: 'Conto mio', tipo: 'corrente');
      });
      // il server non dice l'indirizzo di ritorno: la pagina mostra quello predefinito
      final ponte = PonteFinto()..ritorno = null;
      final client = SupabaseClient(
        'http://localhost:54321',
        'chiave-di-prova',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final sincBanca = SincronizzatoreBanca(archivio, ponte);
      await tester.pumpWidget(
        Servizi(
          archivio: archivio,
          sinc: Sincronizzazione(db, client),
          banca: sincBanca,
          child: GestioneFondiApp(home: CollegamentoBancaPagina(apriIndirizzo: (_) async => true)),
        ),
      );
      await attendi(tester);
      expect(find.textContaining('su richiesta'), findsOneWidget);

      // la pagina guidata: l'indirizzo di ritorno da registrare, i controlli sui campi
      await tester.tap(find.text('Usa la tua applicazione Enable Banking'));
      await attendi(tester);
      expect(find.text('La tua applicazione Enable Banking'), findsOneWidget);
      expect(find.text(indirizzoRitornoPredefinito), findsOneWidget);
      expect(indirizzoRitornoPredefinito, endsWith('.supabase.co/functions/v1/banca/ritorno'));
      // anche le pagine di privacy e termini che Enable Banking chiede, da copiare
      expect(find.text(indirizzoPrivacy), findsOneWidget);
      expect(find.text(indirizzoTermini), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Copia: Privacy policy URL'));
      await tester.tap(find.byTooltip('Copia: Privacy policy URL'));
      await aspetta(tester, find.text('Indirizzo copiato'));
      // quando il server lo dice, vale il suo
      ponte.ritorno = PonteFinto.ritornoFinto;
      await tester.runAsync(sincBanca.caricaStato);
      await tester.pump();
      expect(find.text(PonteFinto.ritornoFinto), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, 'ID dell\'applicazione'), 'app-mia');
      await tester.enterText(find.widgetWithText(TextFormField, 'Chiave privata (contenuto del file .pem)'), 'ciao');
      await tester.ensureVisible(find.text('Salva'));
      await tester.tap(find.text('Salva'));
      await attendi(tester);
      expect(find.textContaining('L\'ID è una sigla come'), findsOneWidget);
      expect(find.textContaining('comprese le righe BEGIN e END'), findsOneWidget);
      expect(ponte.credenziali, isNull);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'ID dell\'applicazione'),
        '0f0f0f0f-1111-2222-3333-444444444444',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Chiave privata (contenuto del file .pem)'),
        '-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----',
      );
      await tester.tap(find.text('Salva'));
      await attendi(tester);
      expect(ponte.credenziali?.appId, '0f0f0f0f-1111-2222-3333-444444444444');
      expect(find.text('Applicazione salvata'), findsOneWidget);
      expect(find.textContaining('ID 0f0f0f0f-1111-2222-3333-444444444444'), findsOneWidget);
      // la chiave non resta nel campo
      expect(find.textContaining('BEGIN PRIVATE KEY'), findsNothing);

      // tornando in Banca: niente "su richiesta", si vede con quale applicazione si collega
      Navigator.of(tester.element(find.text('La tua applicazione Enable Banking'))).pop();
      await tester.pumpAndSettle();
      await attendi(tester);
      expect(find.textContaining('su richiesta'), findsNothing);
      expect(find.text('Colleghi con la tua applicazione Enable Banking'), findsOneWidget);
      await tester.tap(find.text('Collega'));
      await attendi(tester);
      await tester.tap(find.text('Revolut'));
      await attendi(tester);
      expect(ponte.elenco.single.chiavePropria, isTrue);

      // rimozione: il collegamento fatto con lei sparisce, torna "su richiesta"
      await tester.tap(find.text('Gestisci'));
      await attendi(tester);
      await tester.tap(find.text('Rimuovi'));
      await attendi(tester);
      expect(find.text('Togliere la tua applicazione?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Rimuovi'));
      await attendi(tester);
      expect(ponte.credenziali, isNull);
      expect(ponte.elenco, isEmpty);
      Navigator.of(tester.element(find.text('La tua applicazione Enable Banking'))).pop();
      await tester.pumpAndSettle();
      await attendi(tester);
      expect(find.textContaining('su richiesta'), findsOneWidget);
      expect(find.text('Non collegato'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets(
    'banca: sostituisce l\'estratto conto con i movimenti della banca',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      final archivio = Archivio(db, utenteId: () => utente);
      final conto = (await tester.runAsync(() async {
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES ('99999999-0000-0000-0000-000000000001', "
          "'Personale', 'personale', ?)",
          [utente],
        );
        final id = await archivio.creaConto(
          spaceId: '99999999-0000-0000-0000-000000000001',
          nome: 'Revolut personale',
          tipo: 'corrente',
          istituto: 'Revolut',
        );
        final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
        await archivio.importaRevolut(
          esito: leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']),
          contoPerProdotto: {ProdottoRevolut.corrente: id},
          nomeFile: 'estratto.csv',
        );
        return id;
      }))!;
      final ponte = PonteFinto()
        ..transazioni = [
          transazione(ref: 'p1', importo: '18.50', data: '2026-11-23', controparte: 'Pizzeria Esempio'),
          transazione(ref: 'f', importo: '40.00', data: '2026-12-05', controparte: 'Farmacia'),
        ]
        ..saldi = [
          {
            'balance_type': 'CLBD',
            'balance_amount': {'amount': '300.00', 'currency': 'EUR'},
          },
        ];
      final client = SupabaseClient(
        'http://localhost:54321',
        'chiave-di-prova',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final banca = SincronizzatoreBanca(archivio, ponte);
      await tester.runAsync(() async {
        ponte.consenso((await ponte.collega(accountId: conto, banca: 'Revolut')).id);
        await banca.ricarica();
      });
      await tester.pumpWidget(
        Servizi(
          archivio: archivio,
          sinc: Sincronizzazione(db, client),
          banca: banca,
          child: const GestioneFondiApp(home: CollegamentoBancaPagina()),
        ),
      );
      await aspetta(tester, find.textContaining('12 movimenti di questo conto vengono dall\'estratto'));
      expect(find.textContaining('12 movimenti di questo conto vengono dall\'estratto'), findsOneWidget);

      await tester.tap(find.text('Sostituisci l\'estratto'));
      await attendi(tester);
      expect(find.text('Sostituire l\'estratto con i dati della banca?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sostituisci_tutto')));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Sostituisci'));
      await aspetta(tester, find.textContaining('12 movimenti dell\'estratto tolti'));
      expect(find.textContaining('12 movimenti dell\'estratto tolti'), findsOneWidget);
      expect(find.textContaining('2 movimenti nuovi dalla banca'), findsWidgets);
      await attendi(tester);
      expect(find.text('Sostituisci l\'estratto'), findsNothing);
      final dopo = await leggi(tester, () => archivio.movimenti().first);
      expect(dopo, hasLength(2));
      final saldo = await leggi(tester, () => archivio.conti().first);
      expect(saldo.single.saldoCent, 30000);
      await chiudi(tester);
    },
  );
}
