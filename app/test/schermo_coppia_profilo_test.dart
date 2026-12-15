import 'aiuti/tutto_schermo.dart';

void main() {
  preparaBanco();

  testWidgets(
    'coppia: quote dagli stipendi e resoconto del mese da copiare',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      const lei = '22222222-2222-2222-2222-222222222222';
      const personale = '99999999-0000-0000-0000-000000000001';
      final archivio = Archivio(db, utenteId: () => utente);
      late DatiCoppia dati;
      await tester.runAsync(() async {
        await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
          personale,
          utente,
        ]);
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        await db.execute(
          "INSERT INTO space_members (id, space_id, user_id, ruolo, nome_banca, created_at) VALUES "
          "('m1', ?, ?, 'owner', 'MARIO ROSSI', '2026-12-01'), ('m2', ?, ?, 'owner', 'ANNA BIANCHI', '2026-12-02')",
          [coppia, utente, coppia, lei],
        );
        final mio = await archivio.creaConto(spaceId: personale, nome: 'Personale', tipo: 'corrente');
        final comune = await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
        for (final m in [9, 10, 11]) {
          await archivio.creaMovimento(
            accountId: mio,
            entrata: true,
            importoCent: 210000,
            data: DateTime(2026, m, 27),
            descrizione: 'Stipendio',
          );
        }
        await archivio.creaMovimento(
          accountId: comune,
          entrata: false,
          importoCent: 12000,
          data: DateTime(2026, 11, 8),
          descrizione: 'Spesa',
        );
        await archivio.creaMovimento(
          accountId: comune,
          entrata: true,
          importoCent: 50000,
          data: DateTime(2026, 11, 2),
          descrizione: 'Bonifico da MARIO ROSSI',
        );
        dati = (await archivio.coppia.calcola())!;
      });

      await tester.pumpWidget(
        app(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => quoteDaStipendi(context, dati, oggi: DateTime(2026, 12, 3)),
                child: const Text('Quote'),
              ),
            ),
          ),
        ),
      );
      await attendi(tester);
      await tester.tap(find.text('Quote'));
      await aspetta(tester, find.text('Quote in base agli stipendi'));
      // proposto dalle entrate degli ultimi 3 mesi (nessuna categoria di lavoro: tutte le entrate)
      expect(find.text('2100,00'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Reddito netto al mese di Anna Bianchi (€)'), '1400');
      await tester.pump();
      expect(find.text('Tu 60% · Anna Bianchi 40%'), findsOneWidget);
      await tester.tap(find.text('Usa queste quote'));
      await attendi(tester);
      final quote = await leggi(tester, () => db.getAll('SELECT quota_default FROM space_members ORDER BY id'));
      expect(quote.map((r) => r['quota_default']), [60, 40]);

      String? copiato;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copiato = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(app(home: ResocontoCoppiaPagina(oggi: DateTime(2026, 12, 3))));
      await aspetta(tester, find.text('Avete speso insieme'));
      expect(find.text('Novembre 2026'), findsOneWidget);
      expect(find.text(formattaEuro(12000)), findsWidgets);
      expect(find.textContaining('Tu: hai messo ${formattaEuro(50000)}'), findsOneWidget);
      await tester.tap(find.byTooltip('Copia il testo da mandare'));
      await attendi(tester);
      expect(copiato, contains('Resoconto di coppia · Novembre 2026'));
      expect(copiato, contains('Mario ha messo'));
      expect(copiato, isNot(contains('Tu ')));
      await chiudi(tester);
    },
  );

  testWidgets('profilo: eliminare l\'account chiede la parola ELIMINA e spiega cosa sparisce', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await attendi(tester);
    await tester.tap(find.text('Profilo').first);
    await attendi(tester);
    // in cima al profilo solo email e stato; il resto nella pagina Account, Elimina in fondo
    expect(find.text('Elimina account'), findsNothing);
    await tester.tap(find.byIcon(Icons.chevron_right).first);
    await aspetta(tester, find.text('Elimina account'));
    expect(find.text('Cambia password'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Elimina account')).dy,
      greaterThan(tester.getTopLeft(find.text('Esci')).dy),
    );
    await tester.tap(find.text('Elimina account'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminare l\'account?'), findsOneWidget);
    expect(find.textContaining('Vengono cancellati per sempre dal server'), findsOneWidget);
    expect(find.textContaining('Lo spazio di coppia, se c\'è un\'altra persona, passa a lei'), findsOneWidget);
    expect(find.textContaining('prima esporta un backup'), findsOneWidget);
    // il bottone rosso si accende solo con la parola giusta
    FilledButton bottone() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Elimina per sempre'));
    expect(bottone().onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Scrivi ELIMINA per confermare'), 'elimino');
    await tester.pump();
    expect(bottone().onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Scrivi ELIMINA per confermare'), 'elimina');
    await tester.pump();
    expect(bottone().onPressed, isNotNull);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminare l\'account?'), findsNothing);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });
  testWidgets(
    'profilo: promemoria attivabili, ora e notifica di prova',
    timeout: const Timeout(Duration(seconds: 60)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final canale = CanaleFinto();
      late Archivio archivio;
      await tester.pumpWidget(
        app(
          promemoria: (a) {
            archivio = a;
            return GestorePromemoria(a, canale);
          },
        ),
      );
      await attendi(tester);
      await tester.tap(find.text('Profilo').first);
      await attendi(tester);
      await tester.ensureVisible(find.text('Prova una notifica'));
      await tester.pump();
      expect(find.text('Promemoria delle scadenze'), findsOneWidget);
      expect(find.textContaining('arrivano quando l\'app è aperta'), findsOneWidget);
      expect(find.text('09:00'), findsOneWidget);

      await tester.tap(find.text('Prova una notifica'));
      await attendi(tester);
      expect(canale.mostrate, ['Promemoria attivi']);

      await tester.tap(find.widgetWithText(SwitchListTile, 'Promemoria delle scadenze'));
      await attendi(tester);
      expect(await leggi(tester, () => archivio.promemoria.attivi()), isFalse);
      await chiudi(tester);
    },
  );

  testWidgets(
    'coppia: chi deve a chi, entrate da attribuire, pareggio',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const io = '11111111-1111-1111-1111-111111111111';
      const lei = '22222222-2222-2222-2222-222222222222';
      final archivio = Archivio(db, utenteId: () => io);
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        await db.execute(
          "INSERT INTO space_members (id, space_id, user_id, ruolo, nome_banca, created_at) VALUES "
          "('m1', ?, ?, 'owner', 'MARIO ROSSI', '2026-12-01'), ('m2', ?, ?, 'owner', 'ANNA BIANCHI', '2026-12-02')",
          [coppia, io, coppia, lei],
        );
        final conto = await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
        for (final (id, cent, descrizione) in [
          ('t1', 100000, 'MARIO ROSSI'),
          ('t2', 60000, 'ANNA BIANCHI'),
          ('t3', 40000, 'Contanti versati'),
        ]) {
          await db.execute(
            "INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione) "
            "VALUES (?, ?, ?, '2026-12-01', ?, 'entrata', 'registrato', ?)",
            [id, coppia, conto, cent, descrizione],
          );
        }
      });
      final client = SupabaseClient(
        'http://localhost:54321',
        'chiave-di-prova',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      await tester.pumpWidget(
        Servizi(
          archivio: archivio,
          sinc: Sincronizzazione(db, client),
          child: const GestioneFondiApp(home: ConteggioCoppia()),
        ),
      );
      await aspetta(tester, find.text('Anna Bianchi ti deve 200,00 €'));
      expect(find.text('Anna Bianchi ti deve 200,00 €'), findsOneWidget);
      expect(find.text('oppure Anna Bianchi versa 400,00 € sul conto comune'), findsOneWidget);
      expect(find.text('Entrate del conto comune da attribuire'), findsOneWidget);

      // i contanti li ha versati lei
      await tester.tap(find.widgetWithText(OutlinedButton, 'Anna Bianchi'));
      await aspetta(tester, find.text('Siete in pari'));
      expect(find.text('Siete in pari'), findsOneWidget);
      expect(find.text('Entrate del conto comune da attribuire'), findsNothing);
      final attribuita = await leggi(tester, () => db.get("SELECT pagato_da FROM transactions WHERE id = 't3'"));
      expect(attribuita['pagato_da'], lei);

      // una spesa di coppia pagata da me con il mio conto
      await tester.tap(find.text('Aggiungi'));
      await attendi(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Importo (€)'), '30');
      await tester.enterText(find.widgetWithText(TextField, 'Descrizione'), 'Cena');
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.text('Anna Bianchi ti deve 15,00 €'));
      expect(find.text('Anna Bianchi ti deve 15,00 €'), findsOneWidget);
      expect(find.textContaining('Spesa di coppia pagata col proprio conto'), findsOneWidget);

      // lei mi da' i 15 euro
      await tester.tap(find.text('Anna Bianchi ha pagato 15,00 €'));
      await attendi(tester);
      await tester.tap(find.text('Segna'));
      await aspetta(tester, find.text('Siete in pari'));
      expect(find.text('Siete in pari'), findsOneWidget);
      expect(find.textContaining('Pareggio dato'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets(
    'blocco: l\'app chiede il PIN e lo si cambia dal profilo',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final blocco = GestoreBlocco(db);
      await tester.runAsync(() async {
        await blocco.impostaPin('2468');
        await blocco.carica();
      });
      expect(blocco.bloccato, isTrue);

      await tester.pumpWidget(app(blocco: blocco));
      await attendi(tester);
      expect(find.text('Inserisci il PIN per continuare'), findsOneWidget);
      expect(find.text('Cruscotto'), findsNothing); // l'app sotto non si vede

      await tester.enterText(find.byKey(const Key('pin_sblocco')), '0000');
      await tester.tap(find.text('Sblocca'));
      await tester.pump();
      expect(find.text('PIN sbagliato'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('pin_sblocco')), '2468');
      await tester.tap(find.text('Sblocca'));
      await attendi(tester);
      expect(find.text('Inserisci il PIN per continuare'), findsNothing);
      expect(find.text('Cruscotto'), findsWidgets);

      // impostazioni nel profilo
      await tester.tap(find.text('Profilo').first);
      await attendi(tester);
      expect(find.text('Chiedi il PIN all\'apertura'), findsOneWidget);
      await tester.tap(find.text('Cambia il PIN'));
      await attendi(tester);
      await tester.enterText(find.byKey(const Key('pin_attuale')), '1111');
      await tester.enterText(find.byKey(const Key('pin_nuovo')), '13579');
      await tester.enterText(find.byKey(const Key('pin_ripeti')), '13579');
      await tester.tap(find.text('Salva'));
      await tester.pump();
      expect(find.text('PIN sbagliato'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('pin_attuale')), '2468');
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.text('PIN cambiato.'));
      expect(find.text('PIN cambiato.'), findsOneWidget);
      expect(blocco.verificaPin('13579'), isTrue);

      // fuori dall'app per piu' di un minuto: torna il PIN
      blocco.fuori();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(blocco.bloccato, isFalse);
      await chiudi(tester);
    },
  );

  testWidgets(
    'blocco con l\'impronta: proposta dopo il PIN, messaggio se troppi tentativi',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var adesso = DateTime(2026, 12, 9, 10);
      final impronta = ImprontaFinta();
      final blocco = GestoreBlocco(db, biometria: impronta, orologio: () => adesso);
      await tester.runAsync(blocco.carica);
      expect(blocco.bloccato, isFalse);

      await tester.pumpWidget(app(blocco: blocco));
      await attendi(tester);
      await tester.tap(find.text('Profilo').first);
      await attendi(tester);
      await tester.tap(find.text('Chiedi il PIN all\'apertura'));
      await attendi(tester);
      await tester.enterText(find.byKey(const Key('pin_nuovo')), '2468');
      await tester.enterText(find.byKey(const Key('pin_ripeti')), '2468');
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.text('Sbloccare anche con l\'impronta?'));
      await tester.tap(find.text('Sì, attiva'));
      await aspetta(
        tester,
        find.byWidgetPredicate(
          (w) => w is SwitchListTile && w.value && (w.title as Text?)?.data == 'Sblocca con l\'impronta',
        ),
      );
      expect(impronta.chiamate, 1); // conferma prima di attivarla
      expect(blocco.impostazioni.biometria, isTrue);

      // fuori dall'app per due minuti: al ritorno chiede l'impronta, che e' bloccata
      impronta.esito = EsitoBiometria.bloccata;
      blocco.fuori();
      adesso = adesso.add(const Duration(minutes: 2));
      blocco.dentro();
      await aspetta(tester, find.textContaining('Troppi tentativi con l\'impronta'));
      expect(impronta.chiamate, 2);
      expect(find.text('Inserisci il PIN per continuare'), findsOneWidget);

      impronta.esito = EsitoBiometria.riuscita;
      await tester.tap(find.text('Usa l\'impronta'));
      await aspetta(tester, find.text('Chiedi il PIN all\'apertura'));
      expect(blocco.bloccato, isFalse);
      await chiudi(tester);
    },
  );
}
