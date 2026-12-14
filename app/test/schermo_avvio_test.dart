import 'aiuti/tutto_schermo.dart';

void main() {
  preparaBanco();

  testWidgets('la struttura mostra le cinque sezioni', timeout: const Timeout(Duration(seconds: 60)), (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await attendi(tester);
    for (final s in ['Cruscotto', 'Movimenti', 'Pianifica', 'Analisi', 'Profilo']) {
      expect(find.text(s), findsWidgets);
    }
    // le scadenze sono la prima scheda di Pianifica
    await tester.tap(find.text('Pianifica').first);
    await attendi(tester);
    expect(find.text('Scadenze'), findsWidgets);
    expect(find.textContaining('bollette'), findsOneWidget);
    // le cose tecniche stanno in Profilo > Avanzate
    await tester.tap(find.text('Profilo').first);
    await attendi(tester);
    expect(find.text('Registro degli errori'), findsNothing);
    // la voce sta in fondo alla pagina: si scorre finche' e' tutta sullo schermo
    await tester.scrollUntilVisible(find.text('Avanzate'), 120, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avanzate'));
    await aspetta(tester, find.text('Registro degli errori'));
    expect(find.text('Registro degli errori'), findsOneWidget);
    expect(find.text('Licenze'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets(
    'primo avvio: crea lo spazio di coppia e il conto cointestato',
    timeout: const Timeout(Duration(seconds: 60)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app());
      await attendi(tester);
      expect(find.text('Crea spazio di coppia'), findsOneWidget);

      await tester.tap(find.text('Crea spazio di coppia'));
      await aspetta(tester, find.text('Conti condivisi'));

      expect(find.text('Crea spazio di coppia'), findsNothing);
      expect(find.text('Conto cointestato'), findsWidgets);
      expect(find.text('Conti condivisi'), findsOneWidget);
      final spazi = await leggi(tester, () => db.getAll('SELECT nome, tipo FROM spaces'));
      expect(spazi.single['tipo'], 'condiviso');
      await chiudi(tester);
    },
  );

  testWidgets(
    'primo avvio: la guida in quattro passi si apre da sola e crea il primo conto e i contanti',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      final archivio = Archivio(db, utenteId: () => utente);
      await tester.runAsync(
        () => db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
          '99999999-0000-0000-0000-000000000001',
          utente,
        ]),
      );

      await tester.pumpWidget(app());
      // spazio personale senza conti: la guida si apre da sola sopra il cruscotto
      await aspetta(tester, find.text('Come userai l\'app?'));
      expect(find.text('Passo 1 di 4'), findsOneWidget);
      expect(find.text('Da solo'), findsOneWidget);
      await tester.tap(find.text('Avanti'));
      await aspetta(tester, find.text('Il primo conto'));
      await tester.enterText(find.widgetWithText(TextField, 'Nome del conto'), 'Conto principale');
      await tester.enterText(find.widgetWithText(TextField, 'Saldo di oggi (€)'), '1.250,50');
      await tester.tap(find.text('Avanti'));
      await aspetta(tester, find.text('Come arrivano i movimenti?'));
      expect(find.text('Importa l\'estratto conto'), findsOneWidget);
      expect(find.text('Collega la banca'), findsOneWidget);
      await tester.tap(find.text('Avanti'));
      await aspetta(tester, find.text('Dove trovi le cose'));
      expect(find.text('Passo 4 di 4'), findsOneWidget);
      await tester.tap(find.text('Inizia'));

      // di nuovo il cruscotto: i due conti creati, il cointestato ancora da proporre, niente guida
      await aspetta(tester, find.text('Conti personali'));
      expect(find.text('Conto principale'), findsOneWidget);
      expect(find.text('Contanti'), findsWidgets);
      expect(find.text('Hai anche un conto cointestato?'), findsOneWidget);
      expect(find.text('Come userai l\'app?'), findsNothing);
      final conti = await leggi(tester, () => archivio.conti().first);
      expect(conti.singleWhere((c) => c.nome == 'Conto principale').saldoCent, 125050);
      expect(conti.singleWhere((c) => c.nome == 'Contanti').tipo, 'contanti');
      expect(await leggi(tester, archivio.guidaVista), isTrue);
      await chiudi(tester);
    },
  );

  testWidgets('benvenuto: in coppia crea lo spazio, il conto in comune e i contanti, una volta sola', (tester) async {
    tester.view.physicalSize = const Size(900, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const utente = '11111111-1111-1111-1111-111111111111';
    final archivio = Archivio(db, utenteId: () => utente);
    await tester.runAsync(
      () => db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
        '99999999-0000-0000-0000-000000000001',
        utente,
      ]),
    );

    await tester.pumpWidget(app(home: const PaginaBenvenuto()));
    await aspetta(tester, find.text('Come userai l\'app?'));
    await tester.tap(find.text('In coppia: creo io lo spazio'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Nome dello spazio di coppia'), 'Casa');
    await tester.tap(find.text('Avanti'));
    await aspetta(tester, find.text('Il conto in comune'));
    await tester.enterText(find.widgetWithText(TextField, 'Nome del conto cointestato'), 'Conto comune');
    // il secondo "Saldo di oggi" e' quello del conto in comune
    await tester.enterText(find.widgetWithText(TextField, 'Saldo di oggi (€)').last, '300');
    await tester.tap(find.text('Avanti'));
    await aspetta(tester, find.text('Come arrivano i movimenti?'));

    final spazi = await leggi(tester, () => archivio.spazi().first);
    expect(spazi.where((s) => s.condiviso).single.nome, 'Casa');
    final conti = await leggi(tester, () => archivio.conti().first);
    expect(conti.map((c) => c.nome).toSet(), {'Conto corrente', 'Contanti', 'Conto comune'});
    final comune = conti.singleWhere((c) => c.nome == 'Conto comune');
    expect(comune.saldoCent, 30000);
    expect(comune.spazioCondiviso, isTrue);
    expect(conti.singleWhere((c) => c.nome == 'Conto corrente').spazioCondiviso, isFalse);

    // tornando indietro i conti non si ricreano
    await tester.tap(find.text('Indietro'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Fatto: i conti sono creati'), findsOneWidget);
    await tester.tap(find.text('Avanti'));
    await aspetta(tester, find.text('Come arrivano i movimenti?'));
    expect((await leggi(tester, () => archivio.conti().first)).length, 3);
    await chiudi(tester);
  });

  testWidgets('come iniziare: la guida con una sezione per area', (tester) async {
    tester.view.physicalSize = const Size(900, 3800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(home: const PaginaComeIniziare()));
    await aspetta(tester, find.text('Spazi e sezioni'));
    for (final v in guidaComeIniziare) {
      expect(find.text(v.titolo), findsOneWidget);
    }
    expect(find.textContaining('Importa estratto conto'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets('Esc chiude prima il dialogo aperto e poi la pagina intera, mai la prima', (tester) async {
    await tester.pumpWidget(
      app(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Pagina intera')),
                      body: Builder(
                        builder: (c) => TextButton(
                          onPressed: () => showDialog<void>(
                            context: c,
                            builder: (_) => const AlertDialog(title: Text('Dialogo')),
                          ),
                          child: const Text('Apri dialogo'),
                        ),
                      ),
                    ),
                  ),
                ),
                child: const Text('Apri'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    expect(find.text('Pagina intera'), findsOneWidget);
    await tester.tap(find.text('Apri dialogo'));
    await tester.pumpAndSettle();
    expect(find.text('Dialogo'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Dialogo'), findsNothing);
    expect(find.text('Pagina intera'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Pagina intera'), findsNothing);
    expect(find.text('Apri'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Apri'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('etichette dell\'asse: compatte, in euro interi o con i centesimi quando si ripetono', () {
    expect(etichetteAsse([0, 500000, 1000000, 1500000]), ['0 €', '5k €', '10k €', '15k €']);
    expect(etichetteAsse([1000000, 1005000, 1010000]), ['10.000 €', '10.050 €', '10.100 €']);
    // interessi di pochi centesimi al mese: con gli euro interi sarebbe sempre "0 €"
    expect(etichetteAsse([0, 20, 40, 60]), ['0,00 €', '0,20 €', '0,40 €', '0,60 €']);
  });
}
