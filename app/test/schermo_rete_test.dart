import 'aiuti/tutto_schermo.dart';

void main() {
  preparaBanco();

  testWidgets('accesso senza rete: messaggio in italiano; sessione scaduta spiegata', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // nei test dei widget ogni richiesta HTTP riceve un 400 finto: qui serve la rete vera,
    // verso la porta 1 dove nessun server risponde, come senza connessione
    final finto = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = finto);
    await tester.pumpWidget(
      app(
        home: const Accesso(motivo: motivoSessioneScaduta, email: 'mario@example.com'),
        server: 'http://127.0.0.1:1',
      ),
    );
    await attendi(tester);
    expect(find.text(motivoSessioneScaduta), findsOneWidget);
    expect(find.text('mario@example.com'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'password123');
    await tester.tap(find.text('Accedi'));
    // il server di prova non esiste: la richiesta fallisce subito
    await attendi(tester);
    expect(find.text(testoOffline), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets('striscia di stato: offline con modifiche in attesa, modifica rifiutata, Avanzate', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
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
      await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    });
    await tester.pumpWidget(app());
    await attendi(tester);
    final sinc = Servizi.of(tester.element(find.byType(Guscio))).sinc;
    // finche' nessuno ha chiesto il collegamento (schermata di accesso, test) la striscia tace
    await tester.pump(const Duration(seconds: 25));
    expect(find.textContaining('Sei offline'), findsNothing);
    sinc.collegamentoRichiesto.value = true;
    await attendi(tester);
    expect(find.textContaining('Sei offline: '), findsOneWidget);
    expect(find.textContaining('in attesa, partono appena torna la rete'), findsOneWidget);
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pump();
    expect(find.textContaining('Sei offline'), findsNothing);

    // una modifica rifiutata dal server: riga rossa con "Dettagli" che apre Avanzate
    sinc.ultimoRifiuto.value = 'transactions: violazione';
    await tester.pump();
    expect(find.text('Una modifica è stata rifiutata dal server'), findsOneWidget);
    await tester.tap(find.text('Dettagli'));
    await tester.pumpAndSettle();
    await attendi(tester);
    expect(find.text('Avanzate'), findsOneWidget);
    expect(find.textContaining('modifiche in attesa di invio'), findsOneWidget);
    expect(find.text('transactions: violazione'), findsOneWidget);
    Navigator.of(tester.element(find.text('Avanzate'))).pop();
    await tester.pumpAndSettle();
    await chiudi(tester);
  });

  testWidgets('esci: dice quante modifiche non sono ancora state inviate', (tester) async {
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
      await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    });
    await tester.pumpWidget(app());
    await attendi(tester);
    tester.widget<NavigationRail>(find.byType(NavigationRail)).onDestinationSelected!(4);
    await attendi(tester);
    // in cima al profilo solo email e stato: le azioni stanno nella pagina Account
    expect(find.text('Esci'), findsNothing);
    await tester.tap(find.byIcon(Icons.chevron_right).first);
    await aspetta(tester, find.text('Esci'));
    await tester.tap(find.text('Esci'));
    await attendi(tester);
    expect(find.text('Uscire dall\'account?'), findsOneWidget);
    expect(find.textContaining('non ancora inviate al server'), findsOneWidget);
    expect(find.text('Esci comunque'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    await chiudi(tester);
  });

  testWidgets('accesso: password dimenticata chiede l\'email e poi il codice', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(home: const Accesso()));
    await attendi(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'mario@example.com');
    await tester.tap(find.text('Password dimenticata?'));
    await tester.pumpAndSettle();
    expect(find.text('Mandami il codice'), findsOneWidget);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('mario@example.com')), findsOneWidget);
    expect(find.text('Codice dall\'email'), findsNothing);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Mandami il codice'), findsNothing);
    await chiudi(tester);
  });

  testWidgets('aggiornamenti: all\'apertura chiede di aggiornare, "Più tardi" rimanda', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controllo = ControlloAggiornamenti(db, FonteVersioneFissa(12), versione: 10);
    await tester.pumpWidget(app(aggiornamenti: controllo));
    await aspetta(tester, find.text('È disponibile una nuova versione'));
    expect(find.text('È disponibile una nuova versione'), findsOneWidget);
    expect(find.textContaining('Versione 12 (hai la 10)'), findsOneWidget);
    expect(find.text('Aggiorna'), findsOneWidget);
    await tester.tap(find.text('Più tardi'));
    await attendi(tester);
    expect(find.text('È disponibile una nuova versione'), findsNothing);
    final rimandata = await leggi(
      tester,
      () => db.getOptional("SELECT valore FROM impostazioni WHERE id = 'aggiornamento_rimandato'"),
    );
    expect(rimandata!['valore'], contains('"numero":12'));

    // dal profilo: versione installata e controllo a mano
    await tester.tap(find.text('Profilo').first);
    await attendi(tester);
    await tester.ensureVisible(find.text('Versione 10'));
    await tester.pump();
    expect(find.text('Versione 10'), findsOneWidget);
    await tester.tap(find.text('Controlla aggiornamenti'));
    await aspetta(tester, find.text('È disponibile una nuova versione'));
    expect(find.text('È disponibile una nuova versione'), findsOneWidget);
    await tester.tap(find.text('Più tardi'));
    await attendi(tester);
    await chiudi(tester);
  });

  testWidgets('segnala un problema: modulo dal Profilo, invio senza rete in coda, copia', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Registro.azzera();
    addTearDown(Registro.azzera);
    String? copiato;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copiato = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final scrittore = ScrittoreSegnalazioniFinto()..errore = const SocketException('rete assente');
    final segnalazioni = ArchivioSegnalazioni(db, scrittore: scrittore, versione: 94);
    await tester.pumpWidget(app(segnalazioni: segnalazioni));
    await attendi(tester);
    tester.widget<NavigationRail>(find.byType(NavigationRail)).onDestinationSelected!(4);
    await attendi(tester);
    await tester.scrollUntilVisible(find.text('Segnala un problema'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Segnala un problema'));
    await tester.pumpAndSettle();
    expect(find.text('Cosa è successo?'), findsOneWidget);
    expect(find.text('È vuoto: nessun errore registrato su questo dispositivo'), findsOneWidget);

    // vuoto: non parte
    await tester.tap(find.text('Invia'));
    await tester.pumpAndSettle();
    expect(find.text('Scrivi cosa è successo'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Cosa è successo?'), 'Il grafico resta vuoto');
    await tester.tap(find.text('Copia il testo'));
    await tester.pumpAndSettle();
    expect(copiato, contains('Cosa è successo:\nIl grafico resta vuoto'));
    expect(copiato, startsWith('Segnalazione da Gestione Fondi versione 94'));
    // l'avviso "Testo copiato" se ne va prima del prossimo
    await tester.pump(const Duration(seconds: 5));

    await tester.tap(find.text('Invia'));
    await attendi(tester);
    // senza rete resta in coda e il Profilo lo dice
    expect(find.textContaining('Segnalazione salvata, parte da sola appena possibile'), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.text('Cosa è successo?'), findsNothing);
    expect(find.text('1 segnalazione in attesa di rete: parte da sola'), findsOneWidget);
    expect(scrittore.righe, isEmpty);
    await chiudi(tester);
  });

  testWidgets('registro degli errori: elenco, dettagli e testo da copiare', (tester) async {
    Registro.azzera();
    addTearDown(Registro.azzera);
    Registro.errore('Scontrino non inviato', Exception('rete assente'));
    String? copiato;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copiato = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: RigaRegistro())));
    expect(find.text('1 errore negli ultimi 7 giorni'), findsOneWidget);
    await tester.tap(find.text('Registro degli errori'));
    await tester.pumpAndSettle();
    expect(find.text('Scontrino non inviato'), findsOneWidget);
    await tester.tap(find.text('Scontrino non inviato'));
    await tester.pumpAndSettle();
    expect(find.textContaining('rete assente'), findsOneWidget);
    await tester.tap(find.text('Copia'));
    await tester.pumpAndSettle();
    expect(copiato, contains('ERRORE: Scontrino non inviato'));
    expect(find.textContaining('Registro copiato'), findsOneWidget);
  });

  testWidgets('aggiornamenti: "Aggiorna" scarica direttamente il file della nuova versione', (tester) async {
    final controllo = ControlloAggiornamenti(db, FonteVersioneFissa(14, conFile: true), versione: 10);
    final aperti = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => proponiAggiornamento(
                context,
                controllo,
                forza: true,
                apri: (u) async {
                  aperti.add(u);
                  return true;
                },
              ),
              child: const Text('controlla'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('controlla'));
    await aspetta(tester, find.text('È disponibile una nuova versione'));
    expect(find.textContaining('Con "Aggiorna" scarichi'), findsOneWidget);
    await tester.tap(find.text('Aggiorna'));
    await attendi(tester);
    expect(aperti, [Uri.parse('https://github.com/esempio/releases/download/build-14/GestioneFondi-Setup.exe')]);
    expect(find.textContaining('Quando il download finisce'), findsOneWidget);
    await chiudi(tester);
  });
}
