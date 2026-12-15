import 'aiuti/tutto_schermo.dart';

void main() {
  preparaBanco();

  testWidgets(
    'calendario: scadenze dei prossimi mesi e saldo previsto',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      const personale = '99999999-0000-0000-0000-000000000001';
      final archivio = Archivio(db, utenteId: () => utente);
      final adesso = DateTime.now();
      final oggi = DateTime(adesso.year, adesso.month, adesso.day);
      final tra5 = DateTime(oggi.year, oggi.month, oggi.day + 5);
      await tester.runAsync(() async {
        await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
          personale,
          utente,
        ]);
        final conto = await archivio.creaConto(
          spaceId: personale,
          nome: 'Revolut',
          tipo: 'corrente',
          saldoInizialeCent: 20000,
          dataSaldoIniziale: oggi,
        );
        await archivio.scadenze.salva(
          spaceId: personale,
          tipo: 'affitto',
          nome: 'Affitto',
          importoCent: -50000,
          importoStimato: false,
          frequenza: Frequenza.mensile,
          inizio: tra5,
          accountId: conto,
        );
      });

      await tester.pumpWidget(app(home: CalendarioScadenze(oggi: adesso)));
      await aspetta(tester, find.textContaining('sotto zero'));
      expect(find.textContaining('sotto zero'), findsOneWidget);
      if (tra5.month == oggi.month) {
        expect(find.text('Affitto'), findsOneWidget);
        expect(find.textContaining('saldo previsto -300,00'), findsOneWidget);
      }
      // il mese dopo c'e' di nuovo l'affitto
      await tester.tap(find.byTooltip('Mese successivo'));
      await tester.pump();
      expect(find.text('Affitto'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets(
    'controllo abbonamenti: rincari, doppioni, fermi e disattiva',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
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
        final conto = await archivio.creaConto(
          spaceId: personale,
          nome: 'Revolut',
          tipo: 'corrente',
          dataSaldoIniziale: DateTime(oggi.year - 1),
        );
        Future<String> movimento(DateTime data, int cent, String descrizione) => archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: cent,
          data: data,
          descrizione: descrizione,
        );
        final n1 = await movimento(DateTime(oggi.year, oggi.month - 2, 5), 1299, 'Netflix');
        final n2 = await movimento(DateTime(oggi.year, oggi.month - 1, 5), 1399, 'Netflix');
        final p1 = await movimento(DateTime(oggi.year, oggi.month - 5, 1), 4000, 'Palestra');
        for (final (nome, importo, movimenti) in [
          ('Netflix', -1399, [n1, n2]),
          ('Palestra', -4000, [p1]),
        ]) {
          await archivio.scadenze.salva(
            spaceId: personale,
            tipo: 'abbonamento',
            nome: nome,
            importoCent: importo,
            importoStimato: false,
            frequenza: Frequenza.mensile,
            inizio: DateTime(oggi.year, oggi.month - 5, 1),
            accountId: conto,
            movimentiDaCollegare: movimenti,
          );
        }
      });

      await tester.pumpWidget(app(home: const ControlloAbbonamentiPagina()));
      await aspetta(tester, find.text('Aumentati'));
      expect(find.text('Aumentati'), findsOneWidget);
      expect(find.textContaining('Da 12,99'), findsOneWidget);
      expect(find.text('Non pagati da un po\''), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Disattiva'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Disattiva'));
      await aspetta(tester, find.textContaining('Palestra disattivato'));
      await aspetta(tester, find.text('Non pagati da un po\''));
      final attiva = await leggi(tester, () => db.get("SELECT attiva FROM recurrences WHERE nome = 'Palestra'"));
      expect(attiva['attiva'], 0);
      await chiudi(tester);
    },
  );

  testWidgets(
    'scadenze: aggiunge un abbonamento trovato nei movimenti',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      final oggi = DateTime.now();
      await tester.runAsync(() async {
        // categorie sincronizzate solo fino al secondo livello: la voce
        // "Film e serie TV" ricade sul ramo Streaming
        for (final (chiave, parent, livello, nome) in [
          ('spesa.abbonamenti', null, 1, 'Abbonamenti'),
          ('spesa.abbonamenti.streaming', 'spesa.abbonamenti', 2, 'Streaming'),
        ]) {
          await db.execute(
            'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
            [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', nome, chiave],
          );
        }
        final spazio = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut cointestato', tipo: 'corrente');
        for (var i = 1; i <= 4; i++) {
          final d = DateTime(oggi.year, oggi.month - i, 3);
          await db.execute(
            'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, importo_eur_cent, '
            "descrizione) VALUES (?, ?, ?, 'uscita', 'registrato', ?, -1299, -1299, 'Netflix')",
            ['n$i', spazio, conto, '${d.year}-${d.month.toString().padLeft(2, '0')}-03'],
          );
        }
      });

      await tester.pumpWidget(app());
      await attendi(tester);
      await tester.tap(find.text('Pianifica').first);
      // il cruscotto dietro fa piu' letture: si aspetta la proposta
      await aspetta(tester, find.textContaining('Trovati 1 pagamenti ricorrenti'));

      await tester.tap(find.text('Aggiungi'));
      await attendi(tester);
      expect(find.text('Nuova scadenza'), findsWidgets);
      expect(find.widgetWithText(TextField, 'Netflix'), findsOneWidget);
      expect(find.text('Streaming, musica e TV › Film e serie TV'), findsOneWidget);
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.textContaining('Scadenza salvata, con 4 pagamenti'));
      // l'avviso dura 4 secondi: va letto subito, la lista arriva dopo le altre letture
      // (mentre l'editor si chiude l'avviso sta su tutte e due le pagine)
      expect(find.textContaining('Scadenza salvata, con 4 pagamenti'), findsWidgets);
      // la lista arriva dopo le letture del cruscotto dietro e delle proposte
      bool pronta() =>
          find.text('Streaming, musica e TV').evaluate().isNotEmpty &&
          find.textContaining('Trovati').evaluate().isEmpty;
      await finche(tester, () => !pronta());

      expect(find.textContaining('Trovati'), findsNothing);
      expect(find.text('Tutte le scadenze'), findsOneWidget);
      expect(find.text('-12,99 €'), findsWidgets);
      expect(find.text('Streaming, musica e TV'), findsOneWidget);
      final righe = await leggi(
        tester,
        () => db.getAll('SELECT rrule, fornitore, tipo, category_id, giorni_preavviso FROM recurrences'),
      );
      expect(righe.single['rrule'], 'FREQ=MONTHLY;BYMONTHDAY=3');
      expect(righe.single['fornitore'], 'netflix');
      expect(righe.single['tipo'], 'abbonamento');
      expect(righe.single['category_id'], idCategoria('spesa.abbonamenti.streaming'));
      expect(righe.single['giorni_preavviso'], '[7,1]');

      // nuova scadenza: il nome suggerisce la voce, il catalogo si cerca
      tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FloatingActionButton));
      await attendi(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Enel casa');
      await tester.pump();
      await tester.tap(find.text('È Luce? (Luce, gas, acqua e rifiuti)'));
      await tester.pump();
      expect(find.text('Luce, gas, acqua e rifiuti › Luce'), findsOneWidget);
      expect(find.text('Bimestrale'), findsOneWidget);
      await tester.tap(find.text('Luce, gas, acqua e rifiuti › Luce'));
      await attendi(tester);
      await tester.enterText(find.byType(SearchBar), 'bollo auto');
      await tester.pump();
      await tester.tap(find.text('Bollo auto'));
      await attendi(tester);
      expect(find.text('Auto › Bollo auto'), findsOneWidget);
      expect(find.text('Annuale'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Enel casa'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets('piani: obiettivo di risparmio con versamento', timeout: const Timeout(Duration(seconds: 90)), (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    await tester.runAsync(() => archivio.creaSpazioCondiviso('Coppia'));

    await tester.pumpWidget(app());
    await attendi(tester);
    await tester.tap(find.text('Pianifica').first);
    await attendi(tester);
    // le scadenze: elenco o calendario con l'interruttore in alto
    await tester.tap(find.text('Calendario'));
    await aspetta(tester, find.byTooltip('Mese successivo'));
    expect(find.text('Aggiungi una scadenza'), findsNothing);
    await tester.tap(find.text('Elenco'));
    await aspetta(tester, find.text('Aggiungi una scadenza'));
    expect(find.byTooltip('Mese successivo'), findsNothing);

    await tester.tap(find.widgetWithText(Tab, 'Budget'));
    // Il budget fa più letture in sequenza: serve qualche giro in più.
    await aspetta(tester, find.textContaining('Nessun limite ancora'));
    expect(find.textContaining('Nessun limite ancora'), findsOneWidget);

    // obiettivi: nella scheda Risparmi, accanto al piano e a quanto mettere da parte
    await tester.tap(find.widgetWithText(Tab, 'Risparmi'));
    await attendi(tester);
    await tester.tap(find.text('Obiettivi'));
    await aspetta(tester, find.textContaining('Nessun obiettivo ancora'));
    expect(find.textContaining('Nessun obiettivo ancora'), findsOneWidget);
    await tester.tap(find.text('Nuovo obiettivo'));
    await aspetta(tester, find.widgetWithText(TextField, 'Nome'));
    await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Fondo emergenze');
    await tester.enterText(find.widgetWithText(TextField, 'Quanto vuoi mettere da parte (€)'), '1000');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('0,00 € di 1.000,00 € · 0%'));
    expect(find.text('Fondo emergenze'), findsOneWidget);
    expect(find.text('0,00 € di 1.000,00 € · 0%'), findsOneWidget);

    await tester.tap(find.text('Metti da parte'));
    await aspetta(tester, find.text('Versa'));
    await tester.enterText(find.byType(TextField), '250');
    await tester.tap(find.text('Versa'));
    await aspetta(tester, find.text('250,00 € di 1.000,00 € · 25%'));
    await aspetta(tester, find.text('Tu 250,00 €'));
    expect(find.text('250,00 € di 1.000,00 € · 25%'), findsOneWidget);
    expect(find.text('Tu 250,00 €'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets('piani: viaggio con budget, valuta e spesa in contanti', timeout: const Timeout(Duration(seconds: 90)), (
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

    await tester.pumpWidget(app());
    await attendi(tester);
    await tester.tap(find.text('Pianifica').first);
    await aspetta(tester, find.widgetWithText(Tab, 'Viaggi'));
    await tester.tap(find.widgetWithText(Tab, 'Viaggi'));
    await aspetta(tester, find.textContaining('Nessun viaggio o evento'));

    await tester.tap(find.text('Nuovo viaggio o evento'));
    await aspetta(tester, find.widgetWithText(TextField, 'Nome'));
    await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Londra');
    await tester.enterText(find.widgetWithText(TextField, 'Budget (€)'), '1000');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Valuta del posto'));
    await attendi(tester);
    await tester.tap(find.text('Sterlina britannica (GBP)').last);
    await attendi(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Cambio: 1 € = ? GBP'), '0,85');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('Cambio: 1 € = 0,85 GBP'));
    expect(find.text('Londra'), findsWidgets);

    await tester.tap(find.text('Spesa'));
    await aspetta(tester, find.text('Spesa del viaggio'));
    await tester.enterText(find.widgetWithText(TextField, 'Importo (GBP)'), '42,50');
    await tester.pump();
    expect(find.text('Circa 50,00 €'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Per cosa'), 'Taxi');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('Spese (1)'));
    expect(find.text('Spese (1)'), findsOneWidget);
    expect(find.text('Taxi'), findsOneWidget);
    expect(find.textContaining('restano 950,00 €'), findsOneWidget);
    await chiudi(tester);
  });
  testWidgets(
    'piani: spesa prevista una volta sola e quanto mettere da parte',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
      });

      await tester.pumpWidget(app());
      await attendi(tester);
      await tester.tap(find.text('Pianifica').first);
      await aspetta(tester, find.widgetWithText(Tab, 'Risparmi'));
      await tester.tap(find.widgetWithText(Tab, 'Risparmi'));
      await attendi(tester);
      await tester.tap(find.text('Da parte'));
      await aspetta(tester, find.textContaining('Niente da mettere da parte'));

      await tester.tap(find.text('Spesa prevista'));
      await aspetta(tester, find.text('Nuova spesa prevista'));
      expect(find.text('Una volta sola'), findsOneWidget);
      expect(find.text('Quando'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Vacanza');
      await tester.enterText(find.widgetWithText(TextField, 'Importo (€)'), '1200');
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Conto'));
      await attendi(tester);
      await tester.tap(find.text('Cointestato · condiviso').last);
      await attendi(tester);
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.text('Da mettere da parte ogni mese'));

      // oggi stesso: tutto in questo mese
      expect(find.text('Da mettere da parte ogni mese'), findsOneWidget);
      expect(find.text('1.200,00 €'), findsWidgets);
      expect(find.textContaining('entro un mese'), findsOneWidget);
      expect(find.textContaining('Per la spesa qui sotto'), findsOneWidget);
      final salvata = await leggi(tester, () => archivio.scadenze.elenco());
      expect(salvata.single.unaTantum, isTrue);
      expect(salvata.single.mensileCent, 0);
      await chiudi(tester);
    },
  );

  testWidgets('amici: aggiungi chi ti deve e segna la restituzione', timeout: const Timeout(Duration(seconds: 90)), (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    late final String conto;
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      conto = await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
    });

    await tester.pumpWidget(app());
    await attendi(tester);
    await tester.tap(find.text('Movimenti').first);
    await attendi(tester);
    await dalMenu(tester, 'Amici e rimborsi');
    await aspetta(tester, find.textContaining('Nessun conto in sospeso'));

    await tester.tap(find.text('Aggiungi').last);
    await aspetta(tester, find.text('Soldi con un amico'));
    await tester.enterText(find.widgetWithText(TextField, 'Chi'), 'Luca');
    await tester.enterText(find.widgetWithText(TextField, 'Importo (€)'), '40');
    await tester.enterText(find.widgetWithText(TextField, 'Per cosa'), 'Cena');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('ti deve 40,00 €'));
    expect(find.text('Ti devono'), findsOneWidget);

    await tester.tap(find.byTooltip('Azioni'));
    await attendi(tester);
    await tester.tap(find.text('Me li ha dati tutti'));
    await aspetta(tester, find.text('Sistemati (1)'));
    expect(find.textContaining('Nessun conto in sospeso'), findsOneWidget);

    // un reso: rimborso atteso, riconosciuto quando arriva il bonifico
    await tester.tap(find.text('Aggiungi'));
    await aspetta(tester, find.text('Soldi con un amico'));
    await tester.tap(find.text('Rimborso'));
    await attendi(tester);
    expect(find.text('Rimborso atteso'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Da chi'), 'Amazon');
    await tester.enterText(find.widgetWithText(TextField, 'Importo (€)'), '59,90');
    await tester.enterText(find.widgetWithText(TextField, 'Dettaglio'), 'Scarpe');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('Amazon · Reso'));
    expect(find.text('Rimborsi attesi'), findsNWidgets(2)); // totale e scheda
    expect(find.textContaining('Scarpe'), findsOneWidget);

    await tester.runAsync(
      () => archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 5990,
        data: DateTime.now(),
        descrizione: 'AMAZON EU SARL rimborso',
      ),
    );
    await aspetta(tester, find.text('Forse sono arrivati'));
    expect(find.textContaining('Amazon: 59,90 €'), findsOneWidget);
    await tester.tap(find.text('Sì, è il rimborso'));
    await aspetta(tester, find.text('Sistemati (2)'));
    expect(find.text('Forse sono arrivati'), findsNothing);
    expect(find.text('Amazon · Reso'), findsNothing);
    await chiudi(tester);
  });
  testWidgets(
    'garanzie: aggiunge una garanzia e la mostra tra le valide',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
      });

      await tester.pumpWidget(app());
      await attendi(tester);
      await tester.tap(find.text('Movimenti').first);
      await attendi(tester);
      await dalMenu(tester, 'Garanzie');
      await aspetta(tester, find.textContaining('Nessuna garanzia segnata'));

      await tester.tap(find.text('Aggiungi').last);
      await aspetta(tester, find.text('Nuova garanzia'));
      await tester.enterText(find.widgetWithText(TextField, 'Prodotto'), 'Telefono');
      await tester.enterText(find.widgetWithText(TextField, 'Negozio o venditore'), 'Negozio Esempio');
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.text('Valide'));
      expect(find.text('Telefono'), findsOneWidget);
      expect(find.textContaining('Valida fino al'), findsOneWidget);
      await chiudi(tester);
    },
  );
  testWidgets(
    'piano di risparmio: quanto mettere da parte, intensità e riquadro nel cruscotto',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      final adesso = DateTime.now();
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(
          spaceId: coppia,
          nome: 'Cointestato',
          tipo: 'corrente',
          dataSaldoIniziale: DateTime(adesso.year, adesso.month - 2),
        );
        await archivio.creaConto(spaceId: coppia, nome: 'Salvadanaio', tipo: 'salvadanaio');
        // due mesi interi: 2.000 € di entrate e 800 € di spese senza categoria (necessarie)
        for (final m in [adesso.month - 2, adesso.month - 1]) {
          await archivio.creaMovimento(
            accountId: conto,
            entrata: true,
            importoCent: 200000,
            data: DateTime(adesso.year, m, 1),
            descrizione: 'Stipendio',
          );
          await archivio.creaMovimento(
            accountId: conto,
            entrata: false,
            importoCent: 80000,
            data: DateTime(adesso.year, m, 5),
            descrizione: 'Spese',
          );
        }
      });

      await tester.pumpWidget(app());
      await attendi(tester);
      await tester.tap(find.text('Pianifica').first);
      await attendi(tester);
      // la scheda Risparmi si apre sul piano
      await tester.tap(find.widgetWithText(Tab, 'Risparmi'));
      await aspetta(tester, find.text('Dove vanno'));
      // forte: il 60% del margine di 1.200 €
      expect(find.text('720,00 €'), findsWidgets);
      expect(find.textContaining('Il 36% delle entrate del mese'), findsOneWidget);
      expect(find.text('Intensità forte'), findsOneWidget);
      expect(find.text('Fondo emergenza (6 mesi)'), findsOneWidget);
      expect(find.textContaining('restano 480,00 €'), findsOneWidget);

      // prima i risparmi: due conti a mano, il trasferimento si segna qui
      await tester.tap(find.text('Sposta 720,00 € sui risparmi'));
      await aspetta(tester, find.text('Registra il trasferimento'));
      expect(find.text('Salvadanaio · 0,00 €'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Importo (€)'), '200');
      await tester.tap(find.text('Registra il trasferimento'));
      await aspetta(tester, find.textContaining('Già messi da parte 200,00 €'));
      expect(find.text('Già messi da parte 200,00 € · mancano 520,00 €'), findsOneWidget);

      await tester.tap(find.text('Equilibrato'));
      await aspetta(tester, find.text('Intensità equilibrato'));
      expect(find.text('Intensità equilibrato'), findsOneWidget);
      expect(find.textContaining('Il 24% delle entrate del mese'), findsOneWidget);
      expect(find.textContaining('restano 720,00 €'), findsOneWidget);
      expect(await tester.runAsync(() => archivio.pianoRisparmio.intensita()), IntensitaRisparmio.equilibrato);

      // nel cruscotto, con l'intensità scelta
      await tester.tap(find.text('Cruscotto').first);
      await aspetta(tester, find.textContaining('Piano di risparmio: 480,00 €'));
      expect(find.text('Piano di risparmio: 480,00 € da mettere da parte'), findsOneWidget);
      expect(find.textContaining('Fatti 200,00 € · mancano 280,00 €'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets('acquisti a rate: proposta in Scadenze, salvata dal dialogo e riquadro con le rate che restano', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    final adesso = DateTime.now();
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      final conto = await archivio.creaConto(
        spaceId: coppia,
        nome: 'Cointestato',
        tipo: 'corrente',
        saldoInizialeCent: 100000,
        dataSaldoIniziale: DateTime(oggi.year, oggi.month - 3, 1),
      );
      // due rate Klarna da 49,90: 40 e 10 giorni fa
      for (final g in [40, 10]) {
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 4990,
          data: DateTime(oggi.year, oggi.month, oggi.day - g),
          descrizione: 'Klarna*ZALANDO',
        );
      }
    });
    await tester.pumpWidget(app(home: const Scadenze()));
    await aspetta(tester, find.textContaining('sembra la rata di un acquisto'));
    expect(find.text('Klarna · 49,90 € a rata'), findsOneWidget);
    expect(find.textContaining('2 di 3 rate pagate'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Aggiungi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 rate da 49,90 € = 149,70 € in tutto'), findsOneWidget);
    await tester.tap(find.byTooltip('Più'));
    await tester.pump();
    expect(find.textContaining('4 rate da 49,90 € = 199,60 € in tutto'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await aspetta(tester, find.text('Acquisti a rate in corso'));
    expect(find.textContaining('99,80 € ancora da pagare in 2 rate'), findsOneWidget);
    await aspettaCheSparisca(tester, find.textContaining('sembra la rata'));
    final r = await leggi(
      tester,
      () => db.get("SELECT tipo, importo_cent, data_fine FROM recurrences WHERE nome = 'Klarna · 4 rate'"),
    );
    expect(r['tipo'], 'rata');
    expect(r['importo_cent'], -4990);
    expect(r['data_fine'], isNotNull);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });

  testWidgets(
    'budget: dove vanno le entrate di un mese normale e spese senza limite',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      const personale = '99999999-0000-0000-0000-000000000007';
      final archivio = Archivio(db, utenteId: () => utente);
      final adesso = DateTime.now();
      final oggi = DateTime(adesso.year, adesso.month, adesso.day);
      await tester.runAsync(() async {
        await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
          personale,
          utente,
        ]);
        final conto = await archivio.creaConto(
          spaceId: personale,
          nome: 'Revolut',
          tipo: 'corrente',
          saldoInizialeCent: 300000,
          dataSaldoIniziale: DateTime(oggi.year, oggi.month - 5, 1),
        );
        for (var i = 1; i <= 4; i++) {
          await archivio.creaMovimento(
            accountId: conto,
            entrata: true,
            importoCent: 200000,
            data: DateTime(oggi.year, oggi.month - i, 27),
            descrizione: 'Stipendio',
          );
        }
        for (final (chiave, parent, livello, nome) in [
          ('spesa.svago', null, 1, 'Svago'),
          ('spesa.svago.shopping', 'spesa.svago', 2, 'Shopping'),
        ]) {
          await db.execute(
            'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
            [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', nome, chiave],
          );
        }
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 15000,
          data: DateTime(oggi.year, oggi.month, 1),
          descrizione: 'Zalando',
          categoryId: idCategoria('spesa.svago.shopping'),
        );
        await archivio.scadenze.salva(
          spaceId: personale,
          tipo: 'affitto',
          nome: 'Affitto',
          importoCent: -70000,
          importoStimato: false,
          frequenza: Frequenza.mensile,
          inizio: DateTime(oggi.year, oggi.month - 5, 1),
          accountId: conto,
        );
      });
      await tester.pumpWidget(app());
      await attendi(tester);
      await tester.tap(find.text('Pianifica').first);
      await attendi(tester);
      await tester.tap(find.widgetWithText(Tab, 'Budget'));
      await aspetta(tester, find.text('Dove vanno le entrate di un mese normale'));
      expect(find.text('Non assegnato'), findsOneWidget);
      // 2.000 di entrate - 700 di affitto, niente limiti ne' accantonamenti
      expect(find.text('1.300,00 €'), findsOneWidget);
      expect(find.text('Senza limite questo mese: 150,00 €'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Metti un limite'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
      await aspettaCheSparisca(tester, find.textContaining('Senza limite questo mese'));
      await aspetta(tester, find.text('1.150,00 €'));
      expect(find.text('1.150,00 €'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await chiudi(tester);
    },
  );

  testWidgets('controllo abbonamenti: importo da aggiornare con un tocco e bolletta contro l\'anno scorso', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const utente = '11111111-1111-1111-1111-111111111111';
    const personale = '99999999-0000-0000-0000-000000000008';
    final archivio = Archivio(db, utenteId: () => utente);
    final adesso = DateTime.now();
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    await tester.runAsync(() async {
      await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
        personale,
        utente,
      ]);
      final conto = await archivio.creaConto(
        spaceId: personale,
        nome: 'Revolut',
        tipo: 'corrente',
        dataSaldoIniziale: DateTime(oggi.year - 2),
      );
      Future<String> movimento(DateTime data, int cent, String descrizione) => archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: cent,
        data: data,
        descrizione: descrizione,
      );
      final s1 = await movimento(DateTime(oggi.year, oggi.month - 2, 3), 1299, 'Spotify');
      final s2 = await movimento(DateTime(oggi.year, oggi.month - 1, 3), 1299, 'Spotify');
      await archivio.scadenze.salva(
        spaceId: personale,
        tipo: 'abbonamento',
        nome: 'Spotify',
        importoCent: -999,
        importoStimato: false,
        frequenza: Frequenza.mensile,
        inizio: DateTime(oggi.year, oggi.month - 6, 3),
        accountId: conto,
        movimentiDaCollegare: [s1, s2],
      );
      final l1 = await movimento(DateTime(oggi.year, oggi.month - 13, 3), 7000, 'Luce');
      final l2 = await movimento(DateTime(oggi.year, oggi.month - 1, 3), 9500, 'Luce');
      await archivio.scadenze.salva(
        spaceId: personale,
        tipo: 'bolletta',
        nome: 'Luce',
        importoCent: -7000,
        importoStimato: true,
        frequenza: Frequenza.bimestrale,
        inizio: DateTime(oggi.year, oggi.month - 13, 3),
        accountId: conto,
        movimentiDaCollegare: [l1, l2],
      );
    });
    await tester.pumpWidget(app(home: const ControlloAbbonamentiPagina()));
    await aspetta(tester, find.text('Importi da aggiornare'));
    expect(find.textContaining('Salvata a 9,99 €, paghi 12,99 €'), findsOneWidget);
    expect(find.text('Bollette più alte del solito'), findsOneWidget);
    expect(find.textContaining('contro 70,00 € dello stesso periodo dell\'anno scorso'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Aggiorna'));
    await aspetta(tester, find.textContaining('scadenza aggiornata a 12,99 €'));
    await aspettaCheSparisca(tester, find.text('Importi da aggiornare'));
    final r = await leggi(tester, () => db.get("SELECT importo_cent FROM recurrences WHERE nome = 'Spotify'"));
    expect(r['importo_cent'], -1299);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });
}
