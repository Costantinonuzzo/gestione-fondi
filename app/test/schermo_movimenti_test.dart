import 'aiuti/tutto_schermo.dart';

void main() {
  preparaBanco();

  testWidgets('movimenti: una voce in attesa dalla banca è già scalata e lo dice', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const utente = '11111111-1111-1111-1111-111111111111';
    const personale = '99999999-0000-0000-0000-000000000001';
    final archivio = Archivio(db, utenteId: () => utente);
    await tester.runAsync(() async {
      await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
        personale,
        utente,
      ]);
      final revolut = await archivio.creaConto(
        spaceId: personale,
        nome: 'Revolut personale',
        tipo: 'corrente',
        dataSaldoIniziale: DateTime(2026),
      );
      final letti = [
        transazione(ref: 'b1', importo: '3.00', data: '2026-12-08', stato: 'PDNG', controparte: 'Bar Sport'),
      ];
      await archivio.importaDaBanca(
        esito: leggiMovimentiBanca(letti),
        inAttesa: leggiMovimentiInAttesa(letti),
        accountId: revolut,
        nomeBanca: 'Revolut',
      );
    });

    await tester.pumpWidget(app());
    await attendi(tester);
    await tester.tap(find.text('Movimenti').first);
    await aspetta(tester, find.text('Bar Sport'));
    expect(find.textContaining('In attesa · '), findsOneWidget);
    expect(find.byIcon(Icons.hourglass_top), findsOneWidget);
    expect(find.text('-3,00 €'), findsOneWidget);
    await tester.tap(find.text('Bar Sport'));
    await aspetta(tester, find.text(testoInAttesa));
    await chiudi(tester);
  });

  testWidgets(
    'movimenti: spesa a mano dal pulsante + e modifica di più movimenti insieme',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      const personale = '99999999-0000-0000-0000-000000000001';
      final archivio = Archivio(db, utenteId: () => utente);
      await tester.runAsync(() async {
        await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
          personale,
          utente,
        ]);
        await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
        await archivio.creaConto(spaceId: personale, nome: 'Contanti', tipo: 'contanti');
      });

      await tester.pumpWidget(app());
      await attendi(tester);
      await tester.tap(find.text('Movimenti').first);
      await aspetta(tester, find.text('Aggiungi'));
      await aggiungi(tester, 'Spesa');
      await aspetta(tester, find.text('Importo'));
      // per una spesa propone i contanti
      expect(find.textContaining('Contanti ·'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Importo'), '12,50');
      await tester.enterText(find.widgetWithText(TextField, 'Descrizione'), 'Mercato');
      await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
      await aspetta(tester, find.textContaining('salvata'));
      await aspetta(tester, find.text('Mercato'));
      expect(find.textContaining(RegExp(r'Spesa di 12,50.€ salvata')), findsOneWidget);
      final riga = await leggi(
        tester,
        () => db.get('SELECT t.importo_cent, a.nome FROM transactions t JOIN accounts a ON a.id = t.account_id'),
      );
      expect((riga['importo_cent'], riga['nome']), (-1250, 'Contanti'));

      // selezione: segna il movimento come trasferimento interno
      tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await dalMenu(tester, 'Seleziona più movimenti');
      expect(find.text('1 selezionato'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Trasferimento'));
      await aspetta(tester, find.textContaining('segnato come trasferimento interno'));
      expect(find.text('1 movimento segnato come trasferimento interno'), findsOneWidget);
      final tipo = await leggi(tester, () => db.get('SELECT tipo FROM transactions'));
      expect(tipo['tipo'], 'giroconto');
      await chiudi(tester);
    },
  );

  testWidgets('nuova spesa: legge lo scontrino dalla foto e lo allega', timeout: const Timeout(Duration(seconds: 90)), (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
    });
    final scontrini = ArchivioScontrini(db, cartella: Directory('${cartella.path}/scontrini'));
    final lettore = LettoreFinto(
      FotoScontrino(
        byte: Uint8List.fromList(List.filled(64, 7)),
        estensione: 'jpg',
        lettura: LetturaScontrino(totaleCent: 1028, data: DateTime(2026, 12, 6), negozio: 'Supermercato Esempio'),
      ),
    );

    await tester.pumpWidget(app(scontrini: scontrini, lettore: lettore));
    await attendi(tester);
    await tester.tap(find.text('Movimenti').first);
    await aspetta(tester, find.text('Aggiungi'));
    await aggiungi(tester, 'Spesa');
    await aspetta(tester, find.text('Leggi lo scontrino'));
    await tester.tap(find.text('Leggi lo scontrino'));
    await aspetta(tester, find.textContaining('Letto dallo scontrino'));
    expect(find.textContaining('10,28 € · 6 dic 2026 · Supermercato Esempio'), findsOneWidget);
    expect(find.text('10,28'), findsOneWidget);
    expect(lettore.galleria, isFalse);

    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await aspetta(tester, find.textContaining('salvata'));
    final riga = await leggi(
      tester,
      () => db.get(
        'SELECT t.importo_cent, t.data, t.descrizione, '
        '(SELECT COUNT(*) FROM attachments x WHERE x.transaction_id = t.id) AS foto FROM transactions t',
      ),
    );
    expect(
      (riga['importo_cent'], riga['data'], riga['descrizione'], riga['foto']),
      (-1028, '2026-12-06', 'Supermercato Esempio', 1),
    );
    await chiudi(tester);
  });

  testWidgets(
    'sezioni: Personale mostra solo i propri conti e movimenti, Coppia solo il cointestato',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const utente = '11111111-1111-1111-1111-111111111111';
      final archivio = Archivio(db, utenteId: () => utente);
      await tester.runAsync(() async {
        const personale = '99999999-0000-0000-0000-000000000001';
        await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
          personale,
          utente,
        ]);
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        final comune = await archivio.creaConto(spaceId: coppia, nome: 'Revolut cointestato', tipo: 'corrente');
        final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
        final oggi = DateTime.now();
        final data = '${oggi.year}-${oggi.month.toString().padLeft(2, '0')}-01';
        for (final (id, spazio, conto, descrizione) in [
          ('c1', coppia, comune, 'Spesa comune'),
          ('p1', personale, mio, 'Regalo personale'),
        ]) {
          await db.execute(
            'INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione) '
            "VALUES (?, ?, ?, ?, -1000, 'uscita', 'registrato', ?)",
            [id, spazio, conto, data, descrizione],
          );
        }
      });

      // la scelta sta in alto a destra: una pastiglia con la sezione di adesso
      final pastiglia = find.byTooltip(RegExp('^Quali conti guardare'));

      await tester.pumpWidget(app());
      await aspetta(tester, pastiglia);
      await aspetta(tester, find.text('Conti condivisi'));
      expect(find.byTooltip('Quali conti guardare: ora Tutto'), findsOneWidget);
      expect(find.text('Conti condivisi'), findsOneWidget);
      expect(find.text('Conti personali'), findsOneWidget);

      await tester.tap(find.text('Movimenti').first);
      await aspetta(tester, find.text('Regalo personale'));
      expect(find.text('Spesa comune'), findsOneWidget);
      expect(find.text('Regalo personale'), findsOneWidget);

      await aspetta(tester, pastiglia);
      await scegliSezione(tester, 'Personale');
      await aspettaCheSparisca(tester, find.text('Spesa comune'));
      expect(find.text('Spesa comune'), findsNothing);
      expect(find.text('Regalo personale'), findsOneWidget);

      // la scelta vale anche nel cruscotto
      await tester.tap(find.text('Cruscotto').first);
      await aspetta(tester, find.text('Conti personali'));
      expect(find.text('Conti condivisi'), findsNothing);
      expect(find.text('Conti personali'), findsOneWidget);

      expect(find.byTooltip('Quali conti guardare: ora Personale'), findsOneWidget);
      await scegliSezione(tester, 'Coppia');
      await aspetta(tester, find.text('Conti condivisi'));
      expect(find.text('Conti condivisi'), findsOneWidget);
      expect(find.text('Conti personali'), findsNothing);
      await tester.tap(find.text('Movimenti').first);
      await aspetta(tester, find.text('Spesa comune'));
      expect(find.text('Spesa comune'), findsOneWidget);
      expect(find.text('Regalo personale'), findsNothing);
      await chiudi(tester);
    },
  );

  testWidgets(
    'categorizza un movimento e i simili dalla lista movimenti',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final musica = idCategoria('spesa.abbonamenti_digitali.streaming.musica');
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      await tester.runAsync(() async {
        await db.writeTransaction((tx) async {
          for (final (id, parent, livello, nome) in [
            ('m1', null, 1, 'Altro'),
            ('m1c', 'm1', 2, 'Varie'),
            (idCategoria(CategoriePredefinite.daCategorizzare), 'm1c', 3, 'Da categorizzare'),
            ('m2', null, 1, 'Abbonamenti digitali'),
            ('m2c', 'm2', 2, 'Streaming'),
            (musica, 'm2c', 3, 'Musica'),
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
        final spazio = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut personale', tipo: 'corrente');
        final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
        await archivio.importaRevolut(
          esito: leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']),
          contoPerProdotto: {ProdottoRevolut.corrente: conto},
          nomeFile: 'estratto.csv',
        );
      });

      await tester.pumpWidget(app());
      await attendi(tester);
      await tester.tap(find.text('Movimenti').first);
      // la striscia compare solo perche' c'e' qualcosa da categorizzare
      await aspetta(tester, find.textContaining('da categorizzare'));
      expect(find.textContaining(RegExp(r'^\d+ moviment[oi] da categorizzare$')), findsOneWidget);

      await tester.tap(find.text('Google').first);
      await attendi(tester);
      await tester.tap(find.text('Cambia'));
      await attendi(tester);
      await tester.enterText(find.byType(SearchBar).last, 'musica');
      await attendi(tester);
      await tester.tap(find.text('Musica'));
      await attendi(tester);

      expect(find.text('Anche per i movimenti simili?'), findsOneWidget);
      // il testo proposto e' la descrizione: copre anche il rimborso "Google Play Apps"
      expect(find.textContaining('Altri 1 movimenti'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Contiene'), 'google');
      await attendi(tester);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 400));
      await attendi(tester);
      expect(find.textContaining('Altri 1 movimenti'), findsOneWidget);
      await tester.tap(find.text('Applica e ricorda'));
      await attendi(tester);
      await attendi(tester);

      final righe = await leggi(
        tester,
        () => db.getAll('SELECT COUNT(*) AS n FROM transaction_splits WHERE category_id = ?', [musica]),
      );
      expect(righe.single['n'], 2);
      expect(find.textContaining('assegnata ad altri 1 movimenti'), findsOneWidget);

      // il cruscotto mostra la spesa per categoria e porta al dettaglio
      await tester.tap(find.text('Cruscotto').first);
      await attendi(tester);
      // il mese dell'estratto di prova, qualunque sia la data di oggi
      for (var i = 0; i < 36 && find.text('Novembre 2026').evaluate().isEmpty; i++) {
        await tester.tap(
          find.byTooltip(DateTime.now().isAfter(DateTime(2026, 12)) ? 'Mese precedente' : 'Mese successivo'),
        );
        await tester.pump();
      }
      await attendi(tester);
      expect(find.text('Spese per categoria'), findsOneWidget);
      // Google (7,99) e il suo rimborso si annullano: la categoria non compare
      expect(find.text('Abbonamenti digitali'), findsNothing);
      expect(find.text('Altro'), findsOneWidget);
      await tester.tap(find.text('Altro'));
      // il dettaglio legge dal database: si aspetta che arrivi (prima falliva a volte)
      await aspetta(tester, find.text('Bar Centrale'));
      expect(find.text('Bar Centrale'), findsWidgets);
      expect(find.text('Pizzeria Esempio'), findsWidgets);
      expect(find.text('Google'), findsNothing);
      await chiudi(tester);
    },
  );

  testWidgets('anteprima import Revolut con cointestato riconosciuto', (tester) async {
    final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('it', 'IT'),
        supportedLocales: const [Locale('it', 'IT')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ImportaEstratto(
          caricaFile: () async => (nome: 'estratto.csv', byte: Uint8List.fromList(utf8.encode(csv))),
        ),
      ),
    );
    await tester.tap(find.text('Scegli file'));
    await tester.pumpAndSettle();

    expect(find.textContaining('16 righe · 14 movimenti'), findsOneWidget);
    expect(find.text('1.800,00 €'), findsWidgets); // entrate
    expect(find.textContaining('MARIO ROSSI & ANNA BIANCHI'), findsWidgets);
    expect(find.textContaining('Giroconto'), findsWidgets);

    // disattivando il cointestato, il trasferimento torna un'uscita
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.textContaining('Giroconto'), findsWidgets); // restano i salvadanai
  });

  testWidgets(
    'estratto di un\'altra banca: colonne riconosciute, salvataggio e formato ricordato',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      final archivio = Archivio(db, utenteId: () => utente);
      final conto = (await tester.runAsync(() async {
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES ('99999999-0000-0000-0000-000000000002', "
          "'Personale', 'personale', ?)",
          [utente],
        );
        return archivio.creaConto(
          spaceId: '99999999-0000-0000-0000-000000000002',
          nome: 'Conto Banca Esempio',
          tipo: 'corrente',
          saldoInizialeCent: 0,
        );
      }))!;
      // export in Windows-1252, con righe prima dell'intestazione e dal piu' recente
      const csv =
          'Elenco movimenti\n'
          'Data contabile;Data valuta;Descrizione;Accrediti;Addebiti;Saldo\n'
          '03/12/2026;03/12/2026;Pagamento POS Caffè Roma;;2,50;1.297,50\n'
          '02/12/2026;02/12/2026;Bonifico stipendio;1.000,00;;1.300,00\n'
          '01/12/2026;01/12/2026;Addebito utenza luce;;50,00;300,00\n';
      final byte = Uint8List.fromList([for (final c in csv.codeUnits) c]);

      await tester.pumpWidget(app(home: ImportaEstratto(caricaFile: () async => (nome: 'movimenti.csv', byte: byte))));
      await attendi(tester);
      await tester.tap(find.text('Scegli file'));
      await aspetta(tester, find.text('Colonne del file riconosciute'));
      expect(find.text('Colonne del file riconosciute'), findsOneWidget);
      expect(find.textContaining('3 movimenti'), findsOneWidget);
      expect(find.textContaining('Caffè Roma'), findsOneWidget);
      expect(find.text('1.000,00 €'), findsWidgets);

      await tester.tap(find.widgetWithText(DropdownButtonFormField<String?>, 'Conto in cui salvarli'));
      await attendi(tester);
      await tester.tap(find.text('Conto Banca Esempio · personale').last);
      await attendi(tester);
      await tester.tap(find.text('Salva movimenti'));
      await aspetta(tester, find.textContaining('Salvati 3 movimenti'));
      expect(find.textContaining('Salvati 3 movimenti'), findsOneWidget);
      expect(find.textContaining('saldo di partenza preso dall\'estratto'), findsOneWidget);
      final salvati = await leggi(
        tester,
        () => db.getAll(
          'SELECT t.importo_cent, b.formato, a.saldo_iniziale_cent FROM transactions t '
          'JOIN import_batches b ON b.id = t.import_batch_id JOIN accounts a ON a.id = t.account_id '
          'WHERE t.account_id = ? ORDER BY t.data',
          [conto],
        ),
      );
      expect(salvati.map((r) => r['importo_cent']), [-5000, 100000, -250]);
      expect(salvati.map((r) => r['formato']).toSet(), {'csv_generico'});
      expect(salvati.first['saldo_iniziale_cent'], 35000);

      // la volta dopo: stesse colonne e stesso conto, senza doppioni
      await tester.tap(find.text('Cambia file'));
      await aspetta(tester, find.text('Colonne del file (come l\'ultima volta)'));
      expect(find.text('Colonne del file (come l\'ultima volta)'), findsOneWidget);
      await aspetta(tester, find.text('Conto Banca Esempio · personale'));
      expect(find.text('Conto Banca Esempio · personale'), findsOneWidget);
      await tester.tap(find.text('Salva movimenti'));
      await aspetta(tester, find.textContaining('3 erano già presenti'));
      expect(find.textContaining('3 erano già presenti'), findsOneWidget);

      // un file senza colonna degli importi: si chiede di indicarla
      await tester.pumpWidget(
        app(
          home: ImportaEstratto(
            key: const ValueKey('note'),
            caricaFile: () async =>
                (nome: 'note.csv', byte: Uint8List.fromList('Quando;Cosa\n01/12/2026;Spesa\n'.codeUnits)),
          ),
        ),
      );
      await attendi(tester);
      await tester.tap(find.text('Scegli file'));
      await aspetta(tester, find.text('Indica le colonne del file'));
      expect(find.text('Indica le colonne del file'), findsOneWidget);
      expect(find.textContaining('Manca l\'importo'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets(
    'esporta il resoconto: Excel e PDF, periodo, spazio e file salvato',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      await tester.runAsync(() async {
        final spazio = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut cointestato', tipo: 'corrente');
        final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
        await archivio.importaRevolut(
          esito: leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']),
          contoPerProdotto: {ProdottoRevolut.corrente: conto},
          nomeFile: 'estratto.csv',
        );
      });
      String? nome;
      Uint8List? file;
      final client = SupabaseClient(
        'http://localhost:54321',
        'chiave-di-prova',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      await tester.pumpWidget(
        Servizi(
          archivio: archivio,
          sinc: Sincronizzazione(db, client),
          child: GestioneFondiApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => apriEsportazione(
                    context,
                    oggi: () => DateTime(2026, 12, 8),
                    salva: (n, b) async {
                      nome = n;
                      file = b;
                      return 'C:/Documenti/$n';
                    },
                  ),
                  child: const Text('apri'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('apri'));
      await attendi(tester);
      expect(find.text('Dal 1 dicembre 2026 all\'8 dicembre 2026'), findsOneWidget);
      await tester.tap(find.text('3 mesi'));
      await tester.pump();
      expect(find.text('Dal 1 ottobre 2026 all\'8 dicembre 2026'), findsOneWidget);
      await tester.tap(find.text('Comprendi il mese in corso'));
      await tester.pump();
      expect(find.text('Dal 1 settembre 2026 al 30 novembre 2026'), findsOneWidget);
      await tester.tap(find.text('Tutti gli spazi'));
      await attendi(tester);
      await tester.tap(find.text('Coppia · condiviso').last);
      await attendi(tester);
      await tester.tap(find.text('Crea file Excel'));
      await attendi(tester);
      expect(nome, 'Resoconto_Coppia_2026-09_2026-11.xlsx');
      expect(file, isNotNull);
      expect(file!.sublist(0, 2), [0x50, 0x4b]); // zip
      expect(find.textContaining('Resoconto salvato: C:/Documenti/Resoconto_Coppia'), findsOneWidget);
      await attendi(tester);
      expect(find.text('Esporta il resoconto'), findsNothing);

      // lo stesso resoconto in PDF
      await tester.tap(find.text('apri'));
      await attendi(tester);
      await tester.tap(find.text('PDF'));
      await tester.pump();
      await tester.tap(find.text('Crea PDF'));
      await attendi(tester);
      expect(nome, 'Resoconto_Tutti_gli_spazi_2026-12.pdf');
      expect(String.fromCharCodes(file!.sublist(0, 5)), '%PDF-');
      await attendi(tester);
      await tester.pumpWidget(const SizedBox());
      await attendi(tester);
    },
  );

  testWidgets('movimenti: segna e togli un trasferimento interno', timeout: const Timeout(Duration(seconds: 90)), (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    await tester.runAsync(() async {
      final spazio = await archivio.creaSpazioCondiviso('Coppia');
      final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut personale', tipo: 'corrente');
      final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
      await archivio.importaRevolut(
        esito: leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']),
        contoPerProdotto: {ProdottoRevolut.corrente: conto},
        nomeFile: 'estratto.csv',
      );
    });
    Future<Map<String, Object?>> bar() => leggi(
      tester,
      () => db.get(
        "SELECT t.tipo, (SELECT COUNT(*) FROM transaction_splits s WHERE s.transaction_id = t.id "
        "AND s.deleted_at IS NULL) AS righe FROM transactions t WHERE t.descrizione = 'Bar Centrale'",
      ),
    );

    await tester.pumpWidget(app());
    await attendi(tester);
    await tester.tap(find.text('Movimenti').first);
    await aspetta(tester, find.text('Bar Centrale'));
    await tester.tap(find.text('Bar Centrale').first);
    await attendi(tester);
    await tester.tap(find.textContaining('È un trasferimento interno'));
    await aspetta(tester, find.textContaining('Segnato come trasferimento interno'));
    expect(find.textContaining('Segnato come trasferimento interno'), findsOneWidget);
    expect(await bar(), {'tipo': 'giroconto', 'righe': 0});

    await tester.tap(find.text('Bar Centrale').first);
    await attendi(tester);
    expect(find.text('Trasferimento interno (giroconto)'), findsOneWidget);
    await tester.tap(find.textContaining('Non è un trasferimento'));
    await aspetta(tester, find.textContaining('Non è più un trasferimento'));
    expect(await bar(), {'tipo': 'uscita', 'righe': 1});
    await chiudi(tester);
  });

  testWidgets('movimenti: etichetta, scontrino e ricerca avanzata', timeout: const Timeout(Duration(seconds: 90)), (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    final scontrini = ArchivioScontrini(db, cartella: Directory('${cartella.path}/scontrini'));
    await tester.runAsync(() async {
      final spazio = await archivio.creaSpazioCondiviso('Coppia');
      final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut personale', tipo: 'corrente');
      final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
      await archivio.importaRevolut(
        esito: leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']),
        contoPerProdotto: {ProdottoRevolut.corrente: conto},
        nomeFile: 'estratto.csv',
      );
      final bar = (await archivio.movimenti().first).firstWhere((m) => m.descrizione == 'Bar Centrale');
      await scontrini.aggiungi(
        spaceId: spazio,
        transactionId: bar.id,
        byte: Uint8List.fromList('%PDF-1.4 prova'.codeUnits),
        estensione: 'pdf',
      );
    });

    await tester.pumpWidget(app(scontrini: scontrini));
    await attendi(tester);
    await tester.tap(find.text('Movimenti').first);
    await aspetta(tester, find.byTooltip('Con scontrino'));
    expect(find.byTooltip('Con scontrino'), findsOneWidget);

    // etichetta nuova dalla scheda del movimento
    await tester.tap(find.text('Pizzeria Esempio').first);
    await attendi(tester);
    await tester.tap(find.text('Aggiungi un\'etichetta'));
    await attendi(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Vacanza Sicilia');
    await attendi(tester);
    await tester.tap(find.text('Crea "Vacanza Sicilia"'));
    await attendi(tester);
    await aspetta(tester, find.widgetWithText(InputChip, 'Vacanza Sicilia'));
    expect(find.widgetWithText(InputChip, 'Vacanza Sicilia'), findsOneWidget);
    // sul PC largo il dettaglio sta a destra dell'elenco, non in un foglio
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(find.byTooltip('Chiudi il dettaglio'));
    await attendi(tester);
    expect(find.text('Scegli un movimento'), findsOneWidget);
    await aspetta(tester, find.textContaining('#Vacanza Sicilia'));
    expect(find.textContaining('#Vacanza Sicilia'), findsOneWidget);

    // ricerca avanzata per etichetta: il bottone dei filtri sta dentro la casella di ricerca
    await tester.tap(find.byTooltip('Filtri'));
    await attendi(tester);
    expect(find.text('Ricerca avanzata'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Vacanza Sicilia'));
    await attendi(tester);
    await tester.tap(find.text('Mostra 1 movimento'));
    await attendi(tester);
    expect(find.byTooltip('Filtri: 1 attivo'), findsOneWidget);
    expect(find.text('1 movimento · uscite 18,50 €'), findsOneWidget);
    expect(find.text('Bar Centrale'), findsNothing);

    // tolto il filtro, poi solo i movimenti con scontrino
    await tester.tap(
      find.descendant(of: find.widgetWithText(InputChip, '# Vacanza Sicilia'), matching: find.byIcon(Icons.clear)),
    );
    await attendi(tester);
    expect(find.text('Bar Centrale'), findsWidgets);
    await tester.tap(find.byTooltip('Filtri'));
    await attendi(tester);
    await tester.tap(find.text('Solo con scontrino'));
    await attendi(tester);
    await tester.enterText(find.byKey(const Key('importo_minimo')), '4');
    await attendi(tester);
    await tester.tap(find.text('Mostra 1 movimento'));
    await attendi(tester);
    expect(find.byTooltip('Filtri: 2 attivi'), findsOneWidget);
    expect(find.text('Pizzeria Esempio'), findsNothing);

    // ricerca salvata e ripresa con un tocco, dal segnalibro nella casella
    await tester.tap(find.byTooltip('Ricerche salvate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva questa ricerca'));
    await attendi(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Solo scontrini');
    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await aspetta(tester, find.textContaining('"Solo scontrini" salvata'));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.descendant(of: find.byType(InputChip), matching: find.byIcon(Icons.clear)).first);
      await attendi(tester);
    }
    expect(find.byTooltip('Filtri'), findsOneWidget);
    expect(find.text('Pizzeria Esempio'), findsWidgets);
    await tester.tap(find.byTooltip('Ricerche salvate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solo scontrini'));
    await attendi(tester);
    expect(find.byTooltip('Filtri: 2 attivi'), findsOneWidget);
    expect(find.text('Pizzeria Esempio'), findsNothing);

    // lo scontrino nella scheda del movimento
    await tester.tap(find.text('Bar Centrale').first);
    await attendi(tester);
    expect(find.text('Scontrini'), findsOneWidget);
    // l'anteprima arriva dal database: puo' metterci un attimo
    await aspetta(tester, find.text('PDF'));
    expect(find.text('PDF'), findsOneWidget);
    // nei test la piattaforma e' Android: foto dalla galleria (o dalla fotocamera)
    expect(find.text('Dalla galleria'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets('backup: crea il file e lo ripristina senza doppioni', timeout: const Timeout(Duration(seconds: 90)), (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    await tester.runAsync(() async {
      final spazio = await archivio.creaSpazioCondiviso('Coppia');
      final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut cointestato', tipo: 'corrente');
      final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
      await archivio.importaRevolut(
        esito: leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']),
        contoPerProdotto: {ProdottoRevolut.corrente: conto},
        nomeFile: 'estratto.csv',
      );
    });
    final client = SupabaseClient(
      'http://localhost:54321',
      'chiave-di-prova',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final salvati = <String, Uint8List>{};
    await tester.pumpWidget(
      Servizi(
        archivio: archivio,
        sinc: Sincronizzazione(db, client),
        child: GestioneFondiApp(
          home: Scaffold(
            body: SezioneBackup(
              oggi: () => DateTime(2026, 12, 8, 15, 30),
              salva: (nome, byte) async {
                salvati[nome] = byte;
                return '/documenti/$nome';
              },
              scegli: () async => salvati.values.single,
            ),
          ),
        ),
      ),
    );
    await attendi(tester);
    await tester.tap(find.text('Crea un backup completo'));
    await aspetta(tester, find.textContaining('Backup salvato'));
    expect(salvati.keys, ['Backup_Gestione_Fondi_2026-12-08.zip']);
    expect(find.textContaining('(12 movimenti, 0 scontrini)'), findsOneWidget);

    await tester.tap(find.text('Ripristina da un backup'));
    await aspetta(tester, find.text('Ripristinare il backup?'));
    expect(find.textContaining('8 dicembre 2026 alle 15:30, con 12 movimenti'), findsOneWidget);
    await tester.tap(find.text('Ripristina'));
    await aspetta(tester, find.text('Ripristino completato'));
    expect(find.textContaining('Non mancava nulla'), findsOneWidget);
    await tester.tap(find.text('Fatto'));
    await chiudi(tester);
  });

  testWidgets('nuova spesa in valuta: convertita in euro al cambio BCE, con l\'originale nelle note', (tester) async {
    tester.view.physicalSize = const Size(1280, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const utente = '11111111-1111-1111-1111-111111111111';
    const personale = '99999999-0000-0000-0000-000000000001';
    final archivio = Archivio(db, utenteId: () => utente);
    final adesso = DateTime.now();
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    await tester.runAsync(() async {
      await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
        personale,
        utente,
      ]);
      await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
      // cambi gia' scaricati oggi: niente rete nel test
      await archivio.cambi.salva(
        TabellaCambi({
          oggi: {'USD': 1.25, 'GBP': 0.8},
        }, scaricata: adesso),
      );
    });

    await tester.pumpWidget(app());
    await attendi(tester);
    await tester.tap(find.text('Movimenti').first);
    await aspetta(tester, find.text('Aggiungi'));
    await aggiungi(tester, 'Spesa');
    await aspetta(tester, find.text('Importo'));
    await tester.tap(find.text('Pagato in un\'altra valuta?'));
    // i cambi salvati arrivano subito: dollari proposti, sterline nell'elenco
    await aspetta(tester, find.text('USD · Dollaro statunitense'));
    await aspetta(tester, find.textContaining('1 € = 1,25 USD (BCE'));
    await tester.enterText(find.widgetWithText(TextField, 'Importo'), '125');
    await tester.pump();
    expect(find.textContaining('= 100,00 € · 1 € = 1,25 USD (BCE ${oggi.day}/${oggi.month})'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Descrizione'), 'Cena a New York');
    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await aspetta(tester, find.textContaining('salvata'));
    expect(find.textContaining(RegExp(r'Spesa di 100,00.€ salvata')), findsOneWidget);
    final riga = await leggi(tester, () => db.get('SELECT importo_cent, note FROM transactions'));
    expect(riga['importo_cent'], -10000);
    expect(riga['note'], '125,00 USD · 1 € = 1,25 USD (BCE ${oggi.day}/${oggi.month})');
    // un trasferimento e' sempre in euro: passando a Trasferimento la valuta scelta sparisce
    await tester.pump(const Duration(seconds: 5)); // via lo snackbar
    await tester.pumpAndSettle();
    await aggiungi(tester, 'Spesa');
    await aspetta(tester, find.text('Pagato in un\'altra valuta?'));
    await tester.tap(find.text('Pagato in un\'altra valuta?'));
    await aspetta(tester, find.text('USD · Dollaro statunitense'));
    await tester.tap(find.text('Trasferimento'));
    await tester.pumpAndSettle();
    expect(find.text('USD · Dollaro statunitense'), findsNothing);
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Importo')).decoration?.suffixText, '€');
    await tester.tap(find.text('Spesa'));
    await tester.pumpAndSettle();
    expect(find.text('Pagato in un\'altra valuta?'), findsOneWidget);
    Navigator.of(tester.element(find.text('Importo'))).pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });
}
