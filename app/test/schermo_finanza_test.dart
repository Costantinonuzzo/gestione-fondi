import 'aiuti/tutto_schermo.dart';

void main() {
  preparaBanco();

  testWidgets(
    'confronti: mese con anno scorso e media, resoconto dell\'anno',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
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
        await db.execute(
          'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) '
          "VALUES ('cat-svago', NULL, 1, 'spesa', 'Svago', 'spesa.svago_prova')",
        );
        final conto = await archivio.creaConto(
          spaceId: personale,
          nome: 'Revolut',
          tipo: 'corrente',
          dataSaldoIniziale: DateTime(2025),
        );
        for (final (data, importo, entrata) in [
          (DateTime(2025, 12, 3), 10000, false),
          (DateTime(2026, 11, 3), 20000, false),
          (DateTime(2026, 12, 3), 40000, false),
          (DateTime(2026, 12, 1), 200000, true),
        ]) {
          await archivio.creaMovimento(
            accountId: conto,
            entrata: entrata,
            importoCent: importo,
            data: data,
            descrizione: entrata ? 'Stipendio' : 'Concerto',
            categoryId: entrata ? null : 'cat-svago',
          );
        }
      });

      await tester.pumpWidget(app(home: Analisi(oggi: DateTime(2026, 12, 8))));
      await aspetta(tester, find.text('Questo mese'));
      expect(find.text('Dicembre 2026'), findsOneWidget);
      // il mese non e' finito: 100 € dell'anno scorso e 150 € di media sono riportati
      // ai primi 8 giorni (25,81 € e 38,71 €) e le uscite (400 €) si confrontano con quelli
      expect(find.text('Anno scorso a oggi'), findsOneWidget);
      expect(find.text('Media a oggi'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^25,81.€$')), findsWidgets);
      expect(find.textContaining(RegExp(r'^38,71.€$')), findsWidgets);
      expect(find.text('+1450%'), findsWidgets);
      expect(find.text('+933%'), findsWidgets);
      expect(find.textContaining('riportati ai primi 8 giorni'), findsOneWidget);
      expect(find.text('Svago'), findsOneWidget);

      // un mese passato si confronta per intero
      await tester.tap(find.byTooltip('Precedente'));
      await aspetta(tester, find.text('Novembre 2026'));
      expect(find.text('Media'), findsOneWidget);
      expect(find.text('Anno scorso'), findsOneWidget);
      expect(find.text('+100%'), findsWidgets); // 200 € contro la media di 100 € (dicembre 2025)
      await tester.tap(find.byTooltip('Successivo'));
      await aspetta(tester, find.text('Dicembre 2026'));

      await tester.tap(find.text('Svago'));
      await aspetta(tester, find.textContaining('Ultimi 12 mesi'));
      expect(find.textContaining(RegExp(r'Ultimi 12 mesi: 600,00.€')), findsOneWidget);
      Navigator.of(tester.element(find.textContaining('Ultimi 12 mesi'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Anno'));
      await aspetta(tester, find.text('Spese dell\'anno per categoria'));
      expect(find.text('2026'), findsOneWidget);
      // con tre movimenti la stagionalita' non si puo' ancora vedere
      await aspetta(tester, find.textContaining('Servono almeno 12 mesi interi'));
      expect(find.textContaining('mese più caro: dicembre'), findsOneWidget);
      expect(find.textContaining('Hai messo da parte il 70%'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets(
    'spese detraibili: stima, scontrini mancanti, file per il CAF',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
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
        await db.execute(
          'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, rif_730) '
          "VALUES ('cat-farmacia', NULL, 1, 'spesa', 'Farmacia', 'spesa.farmacia_prova', 'Spese sanitarie')",
        );
        final conto = await archivio.creaConto(
          spaceId: personale,
          nome: 'Revolut',
          tipo: 'corrente',
          dataSaldoIniziale: DateTime(2025),
        );
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 52911,
          data: DateTime(2025, 5, 4),
          descrizione: 'Dentista',
          categoryId: 'cat-farmacia',
        );
      });
      String? salvato;
      await tester.pumpWidget(
        app(
          home: SpeseDetraibili(
            oggi: DateTime(2026, 3, 1),
            salva: (nome, byte) async {
              salvato = nome;
              return '/documenti/$nome';
            },
          ),
        ),
      );
      await aspetta(tester, find.text('Detrazione stimata'));
      expect(find.text('Spese del 2025'), findsOneWidget);
      expect(find.text('Dentista'), findsOneWidget);
      // (529,11 - 129,11) x 19% = 76 €
      expect(find.text(formattaEuro(7600)), findsWidgets);
      expect(find.text('1 spesa senza scontrino'), findsOneWidget);

      await tester.tap(find.text('Esporta per il CAF'));
      await aspetta(tester, find.textContaining('File salvato'));
      expect(salvato, 'Spese_detraibili_2025.xlsx');
      expect(find.text('File salvato: /documenti/Spese_detraibili_2025.xlsx'), findsOneWidget);

      await tester.tap(find.byTooltip('Anno precedente'));
      await aspetta(tester, find.text('Nessuna spesa detraibile nel 2024'));
      expect(find.text('Nessuna spesa detraibile nel 2024'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets(
    'letture del contatore: nuova lettura dal dialogo e consumo medio',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      const personale = '99999999-0000-0000-0000-000000000001';
      final archivio = Archivio(db, utenteId: () => utente);
      late Scadenza luce;
      await tester.runAsync(() async {
        await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
          personale,
          utente,
        ]);
        final (id, _) = await archivio.scadenze.salva(
          spaceId: personale,
          tipo: 'bolletta',
          nome: 'Luce',
          importoCent: -8000,
          importoStimato: true,
          frequenza: Frequenza.bimestrale,
          inizio: DateTime(2026, 1, 20),
        );
        await archivio.aggiungiLettura(
          spaceId: personale,
          recurrenceId: id,
          data: DateTime(2026, 1, 30),
          lettura: 1000,
          unita: 'kWh',
        );
        luce = (await archivio.scadenze.elenco()).single;
      });

      await tester.pumpWidget(
        app(
          home: LettureContatore(scadenza: luce, oggi: () => DateTime(2026, 3, 1)),
        ),
      );
      await aspetta(tester, find.text('Serve un\'altra lettura'));
      expect(find.text('1.000 kWh'), findsOneWidget);

      await tester.tap(find.text('Nuova lettura'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ultima: 1.000 il'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Numero sul contatore'), '1.300,5');
      await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
      await aspetta(tester, find.text('Consumo medio'));
      expect(find.text('10,0 kWh al giorno'), findsOneWidget);
      expect(find.textContaining('+300,5 in 30 giorni'), findsOneWidget);
      expect(find.text('Consumo al mese (kWh)'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets('analisi: flusso dei soldi e calendario delle spese', timeout: const Timeout(Duration(seconds: 90)), (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    final oggi = DateTime.now();
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      final conto = await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 150000,
        data: DateTime(oggi.year, oggi.month, 1),
        descrizione: 'Stipendio',
      );
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 4250,
        data: DateTime(oggi.year, oggi.month, 1),
        descrizione: 'Pizzeria Esempio',
      );
    });

    await tester.pumpWidget(app());
    await attendi(tester);
    await tester.tap(find.text('Analisi').first);
    await attendi(tester);
    await tester.tap(find.text('Flusso dei soldi'));
    await aspetta(tester, find.textContaining('Sono entrati 1.500,00 €'));
    expect(find.textContaining('Ne sono rimasti 1.457,50 €'), findsOneWidget);
    expect(find.byType(GraficoFlusso), findsOneWidget);

    await tester.tap(find.text('Calendario'));
    await aspetta(tester, find.textContaining('Speso 42,50 € in 1 giorni'));
    await tester.tap(find.byTooltip('1: 42,50 € (1 movimenti)'));
    await aspetta(tester, find.text('Pizzeria Esempio'));
    await chiudi(tester);
  });
  testWidgets(
    'salute: regola 50/30/20 e autonomia senza entrate su schermo stretto',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      final oggi = DateTime.now();
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(
          spaceId: coppia,
          nome: 'Cointestato',
          tipo: 'corrente',
          saldoInizialeCent: 300000,
          dataSaldoIniziale: DateTime(oggi.year, oggi.month - 4, 1),
        );
        for (var i = 1; i <= 3; i++) {
          await archivio.creaMovimento(
            accountId: conto,
            entrata: true,
            importoCent: 200000,
            data: DateTime(oggi.year, oggi.month - i, 27),
            descrizione: 'Stipendio',
          );
          await archivio.creaMovimento(
            accountId: conto,
            entrata: false,
            importoCent: 150000,
            data: DateTime(oggi.year, oggi.month - i, 5),
            descrizione: 'Spese',
          );
        }
      });

      await tester.pumpWidget(app(home: const PaginaSalute()));
      await aspetta(tester, find.text('Regola 50/30/20'));
      expect(find.text('Se le entrate si fermassero oggi'), findsOneWidget);
      expect(find.textContaining('Con le spese di adesso: 3,0 mesi'), findsOneWidget);
      expect(find.text('Risparmio'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await chiudi(tester);
    },
  );
  testWidgets(
    'ISEE e bollo: giacenza e saldo per conto, tasso del conto deposito',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      final anno = DateTime.now().year - 1;
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        await archivio.creaConto(
          spaceId: coppia,
          nome: 'Cointestato',
          tipo: 'corrente',
          saldoInizialeCent: 600000,
          dataSaldoIniziale: DateTime(anno),
        );
        await archivio.creaConto(
          spaceId: coppia,
          nome: 'Deposito',
          tipo: 'risparmio',
          saldoInizialeCent: 1000000,
          dataSaldoIniziale: DateTime(anno),
        );
      });

      await tester.pumpWidget(app(home: const PaginaGiacenze()));
      await aspetta(tester, find.text('Per l\'ISEE ${anno + 2}'));
      expect(find.text('Cointestato'), findsOneWidget);
      expect(find.text('6.000,00 €'), findsWidgets);
      await tester.tap(find.text('Inserisci il tasso'));
      await aspetta(tester, find.text('Tasso lordo annuo (%)'));
      await tester.enterText(find.byType(TextField), '2,5');
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.text('Guadagno netto'));
      expect(find.text('165,00 €'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await chiudi(tester);
    },
  );
  testWidgets(
    'consigli: punti di attenzione nel cruscotto, elenco e nascondi',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      final adesso = DateTime.now();
      String giorno(int mesiFa, int g) {
        final d = DateTime(adesso.year, adesso.month - mesiFa, g);
        return '${d.year}-${d.month.toString().padLeft(2, '0')}-${g.toString().padLeft(2, '0')}';
      }

      await tester.runAsync(() async {
        for (final (id, parent, livello, nome, necessita) in [
          ('c1', null, 1, 'Svago', null),
          ('c2', 'c1', 2, 'Ristoranti', 'discrezionale'),
          ('c3', null, 1, 'Casa', null),
          ('c4', 'c3', 2, 'Utenze', 'essenziale'),
        ]) {
          await db.execute(
            'INSERT INTO categories (id, parent_id, livello, tipo, nome, necessita) VALUES (?, ?, ?, ?, ?, ?)',
            [id, parent, livello, 'spesa', nome, necessita],
          );
        }
        final spazio = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut cointestato', tipo: 'corrente');
        var n = 0;
        Future<void> movimento(String data, int cent, String? categoria, String tipo) async {
          final id = 'm${n++}';
          await db.execute(
            'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, descrizione) '
            "VALUES (?, ?, ?, ?, 'registrato', ?, ?, 'prova')",
            [id, spazio, conto, tipo, data, cent],
          );
          await db.execute(
            'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) '
            'VALUES (?, ?, ?, ?, ?)',
            ['s$id', spazio, id, categoria, cent],
          );
        }

        for (var m = 3; m >= 1; m--) {
          await movimento(giorno(m, 1), 150000, null, 'entrata');
          await movimento(giorno(m, 5), -100000, 'c4', 'uscita');
          await movimento(giorno(m, 15), m == 1 ? -60000 : -10000, 'c2', 'uscita');
        }
      });

      await tester.pumpWidget(app());
      // i consigli fanno diverse letture in sequenza
      await finche(tester, () => find.text('Punti di attenzione').evaluate().isEmpty);
      expect(find.text('Punti di attenzione'), findsOneWidget);
      // conto senza saldo, uscite (1.600) oltre le entrate (1.500), ristoranti +500%
      expect(find.text('Fondo emergenza: ancora da costruire'), findsOneWidget);
      expect(find.textContaining('Svago › Ristoranti: +500%'), findsOneWidget);

      await tester.tap(find.textContaining('Tutti i consigli'));
      await aspetta(tester, find.textContaining('Perché: '));
      expect(find.text('Consigli'), findsOneWidget);
      expect(find.textContaining('Perché: '), findsWidgets);
      expect(find.textContaining('non consulenza finanziaria'), findsOneWidget);
      final prima = find.text('Nascondi').evaluate().length;

      await tester.tap(find.text('Nascondi').first);
      await finche(tester, () => find.text('Nascondi').evaluate().length == prima);
      expect(find.text('Nascondi').evaluate().length, prima - 1);
      expect(find.text('Mostra il consiglio nascosto'), findsOneWidget);
      await chiudi(tester);
    },
  );
  testWidgets(
    'patrimonio: riquadro nel cruscotto e schermata con i periodi',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const utente = '11111111-1111-1111-1111-111111111111';
      final archivio = Archivio(db, utenteId: () => utente);
      final oggi = DateTime.now();
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(
          spaceId: coppia,
          nome: 'Revolut cointestato',
          tipo: 'corrente',
          saldoInizialeCent: 100000,
          dataSaldoIniziale: DateTime(oggi.year, oggi.month - 3, 1),
        );
        final ieri = DateTime(oggi.year, oggi.month, oggi.day - 1).toIso8601String().substring(0, 10);
        await db.execute(
          "INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione) "
          "VALUES ('t1', ?, ?, ?, -2500, 'uscita', 'registrato', 'Spesa')",
          [coppia, conto, ieri],
        );
      });
      await tester.pumpWidget(app());
      await finche(tester, () => find.text('Patrimonio netto').evaluate().isEmpty);
      expect(find.text('Patrimonio netto'), findsOneWidget);
      expect(find.text('975,00 €'), findsWidgets);
      await tester.tap(find.text('Patrimonio netto'));
      await finche(tester, () => find.text('Saldi dei conti').evaluate().isEmpty);
      expect(find.text('Saldi dei conti'), findsOneWidget);
      expect(find.text('di coppia · -25,00 € in 6 mesi'), findsOneWidget);
      await aspetta(tester, find.text('Se continui così'));
      expect(find.text('Se continui così'), findsOneWidget);
      await tester.tap(find.text('12 mesi'));
      await attendi(tester);
      expect(find.textContaining('in 12 mesi'), findsWidgets);
      await chiudi(tester);
    },
  );

  testWidgets(
    'conto deposito: si riempie dal conto Revolut e calcola gli interessi come la banca',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      late List<Spazio> spazi;
      late String revolut;
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        revolut = await archivio.creaConto(
          spaceId: coppia,
          nome: 'Revolut cointestato',
          tipo: 'corrente',
          istituto: 'Revolut',
        );
        spazi = await archivio.spazi().first;
      });
      await tester.pumpWidget(
        app(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(onPressed: () => aggiungiConto(context, spazi), child: const Text('nuovo')),
                  TextButton(
                    onPressed: () async {
                      final c = (await archivio.conti().first).firstWhere((c) => c.nome == 'Deposito');
                      if (context.mounted) {
                        await apriInteressiDeposito(context, contoId: c.id, nome: c.nome, cointestato: true);
                      }
                    },
                    child: const Text('interessi'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('nuovo'));
      await aspetta(tester, find.text('Nuovo conto'));
      await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Deposito');
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Tipo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conto deposito').last);
      await tester.pumpAndSettle();
      expect(find.text('Si riempie dal conto'), findsOneWidget);
      expect(find.text('Revolut cointestato (condiviso)'), findsOneWidget, reason: 'proposto: stessa banca');
      await tester.tap(find.text('Non calcolarli'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Come Revolut, piano Metal').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Saldo di oggi (€)'), '1000');
      await tester.tap(find.text('Crea'));
      await aspettaCheSparisca(tester, find.text('Nuovo conto'));
      final (padre, impostazioni) = (await tester.runAsync(() async {
        final c = await db.get("SELECT id, conto_padre_id FROM accounts WHERE nome = 'Deposito'");
        return (c['conto_padre_id'] as String?, await archivio.interessiDeposito.impostazioni(c['id'] as String));
      }))!;
      expect(padre, revolut);
      expect(impostazioni?.piano, PianoRevolut.metal);
      expect(impostazioni?.tassoLordo, isNull);

      // le impostazioni degli interessi: piano e tasso di una promozione
      await tester.tap(find.text('interessi'));
      await aspetta(tester, find.text('Interessi di Deposito'));
      expect(find.text('Metal cointestato, 2,50% lordo'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Tasso lordo diverso (%)'), '3,5');
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.textContaining('calcolati ogni giorno: 3,50% lordo'));
      final dopo = await tester.runAsync(
        () async => archivio.interessiDeposito.impostazioni(
          (await db.get("SELECT id FROM accounts WHERE nome = 'Deposito'"))['id'] as String,
        ),
      );
      expect(dopo?.tassoLordo, 3.5);
      await chiudi(tester);
    },
  );

  testWidgets(
    'cruscotto: saldo disponibile senza il deposito, messi da parte a parte, il deposito apre la sua pagina',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      final adesso = DateTime.now();
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        await archivio.creaConto(
          spaceId: coppia,
          nome: 'Cointestato',
          tipo: 'corrente',
          saldoInizialeCent: 150000,
          dataSaldoIniziale: DateTime(adesso.year, adesso.month, adesso.day),
        );
        await archivio.creaConto(
          spaceId: coppia,
          nome: 'Deposito',
          tipo: 'risparmio',
          saldoInizialeCent: 1000000,
          dataSaldoIniziale: DateTime(adesso.year, adesso.month, adesso.day),
        );
      });

      await tester.pumpWidget(app());
      await aspetta(tester, find.text('Messi da parte 10.000,00 € (deposito e salvadanai)'));
      expect(find.text('Messi da parte 10.000,00 € (deposito e salvadanai)'), findsOneWidget);
      expect(find.text('1.500,00 €'), findsWidgets, reason: 'saldo disponibile e conto');
      // i conti messi da parte hanno il loro riquadro, con il totale accanto al titolo
      await aspetta(tester, find.text('Messi da parte'));
      expect(find.text('Messi da parte'), findsOneWidget);
      expect(find.text('10.000,00 €'), findsWidgets);
      expect(find.text('Totale 11.500,00 €'), findsOneWidget);

      await tester.ensureVisible(find.text('Deposito'));
      await tester.tap(find.text('Deposito'));
      await aspetta(tester, find.text('Andamento del saldo'));
      expect(find.text('Andamento del saldo'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await chiudi(tester);
    },
  );

  testWidgets(
    'conto deposito: pagina con andamento, saldo previsto e interessi mese per mese',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(900, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      final adesso = DateTime.now();
      late String deposito;
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        deposito = await archivio.creaConto(
          spaceId: coppia,
          nome: 'Deposito',
          tipo: 'risparmio',
          saldoInizialeCent: 1000000,
          dataSaldoIniziale: DateTime(adesso.year, adesso.month, adesso.day - 40),
        );
        await archivio.interessiDeposito.salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
      });

      await tester.pumpWidget(app(home: PaginaContoDeposito(contoId: deposito)));
      await aspetta(tester, find.text('Andamento del saldo'));
      expect(find.text('Saldo di oggi'), findsOneWidget);
      expect(find.text('Interessi netti nel ${adesso.year}'), findsOneWidget);
      expect(find.text('In un anno con questo saldo'), findsOneWidget);
      expect(find.text('Metal cointestato, 2,50% lordo'), findsOneWidget);
      expect(find.text('Se lo lasci così'), findsOneWidget, reason: 'legenda della previsione');
      expect(find.byType(LineeSaldi), findsOneWidget);
      expect(find.text('Interessi mese per mese'), findsOneWidget);
      expect(find.byType(ColonneMensili), findsOneWidget);
      expect(
        find.text('${nomeMese(adesso.month)[0].toUpperCase()}${nomeMese(adesso.month).substring(1)} ${adesso.year}'),
        findsOneWidget,
      );
      expect(find.textContaining('ritenuta 26%'), findsWidgets);

      // senza interessi: invito a calcolarli
      await tester.runAsync(() => archivio.interessiDeposito.salva(deposito, null));
      await aspetta(tester, find.text('Gli interessi non sono calcolati'));
      expect(find.text('Se lo lasci così'), findsNothing);
      await tester.tap(find.text('Calcola'));
      await aspetta(tester, find.text('Interessi di Deposito'));
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();

      await dalMenu(tester, 'Modifica conto');
      await aspetta(tester, find.text('Si riempie dal conto'));
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await chiudi(tester);
    },
  );

  testWidgets(
    'conto deposito: "Aggiorna saldo" controlla il tasso vero e propone quello nuovo',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(900, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      final adesso = DateTime.now();
      final oggi = DateTime(adesso.year, adesso.month, adesso.day);
      final partenza = DateTime(adesso.year, adesso.month, adesso.day - 40);
      late String deposito;
      await tester.runAsync(() async {
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        deposito = await archivio.creaConto(
          spaceId: coppia,
          nome: 'Deposito',
          tipo: 'risparmio',
          saldoInizialeCent: 1000000,
          dataSaldoIniziale: partenza,
        );
        await archivio.interessiDeposito.salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
      });
      // saldo che la banca avrebbe col 2,25% invece del 2,50%
      final saldoBanca =
          1000000 +
          calcolaInteressiDeposito(
            dal: partenza,
            saldoInizialeCent: 1000000,
            movimenti: const {},
            scaglioni: const [Scaglione(null, 2.25)],
            oggi: oggi,
          ).fold<int>(0, (t, m) => t + m.nettiCent);
      String testo(int cent) => '${cent ~/ 100},${(cent % 100).toString().padLeft(2, '0')}';
      Future<void> aggiornaSaldo(int cent) async {
        await tester.tap(find.widgetWithText(TextButton, 'Aggiorna saldo'));
        await aspetta(tester, find.text('Saldo in banca (€)'));
        await tester.enterText(find.widgetWithText(TextField, 'Saldo in banca (€)'), testo(cent));
        await tester.tap(find.text('Aggiorna'));
      }

      await tester.pumpWidget(app(home: PaginaContoDeposito(contoId: deposito)));
      await aspetta(tester, find.text('Metal cointestato, 2,50% lordo'));

      // 500 € in piu': non e' il tasso, si controlla prima
      await aggiornaSaldo(saldoBanca + 50000);
      await aspetta(tester, find.text('Manca un movimento?'));
      expect(find.text('Manca un movimento?'), findsOneWidget);
      expect(find.textContaining('Il saldo in banca è più alto di'), findsOneWidget);
      await tester.tap(find.text('Controllo prima'));
      await tester.pumpAndSettle();
      expect(
        await leggi(
          tester,
          () => db.getAll('SELECT 1 FROM transactions WHERE account_id = ? AND descrizione = ?', [
            deposito,
            ArchivioInteressiDeposito.descrizioneAllineamento,
          ]),
        ),
        isEmpty,
      );

      // il saldo si spiega col 2,25%: l'app lo propone e lo usa da quando parte il conto
      await aggiornaSaldo(saldoBanca);
      await aspetta(tester, find.text('Revolut ha cambiato il tasso?'));
      expect(find.text('Lascia 2,50%'), findsOneWidget);
      await tester.tap(find.text('Usa 2,25%'));
      await aspetta(tester, find.textContaining('tasso 2,25% dal'));
      expect(find.textContaining('tasso 2,25% dal'), findsOneWidget);
      final imp = await leggi(tester, () => archivio.interessiDeposito.impostazioni(deposito));
      expect(imp!.cambi.single.dal, partenza);
      expect(imp.cambi.single.tassoLordo, 2.25);
      await aspetta(tester, find.textContaining('2,25% lordo dal'));
      expect(find.textContaining('2,25% lordo dal'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await chiudi(tester);
    },
  );

  testWidgets('il tuo anno: copertina, momenti e anno dopo', timeout: const Timeout(Duration(seconds: 90)), (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 2600);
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
        dataSaldoIniziale: DateTime(adesso.year, adesso.month),
      );
      Future<void> movimento(int giorno, int cent, String descrizione) => archivio.creaMovimento(
        accountId: conto,
        entrata: cent > 0,
        importoCent: cent.abs(),
        data: DateTime(adesso.year, adesso.month, giorno),
        descrizione: descrizione,
      );
      await movimento(1, 200000, 'Stipendio');
      for (final g in [1, 1, 1]) {
        await movimento(g, -3000, 'ESSELUNGA 12 MILANO');
      }
      await movimento(1, -60000, 'OFFICINA ESEMPIO');
    });

    await tester.pumpWidget(app(home: PaginaIlTuoAnno(anno: adesso.year)));
    await aspetta(tester, find.text('Spesa più grande'));
    expect(find.text('1.310,00 € rimasti'), findsOneWidget);
    expect(find.textContaining('hai tenuto il 66% delle entrate'), findsOneWidget);
    expect(find.text('600,00 €'), findsNWidgets(2)); // spesa più grande e dove hai speso di più
    expect(find.text('Il posto più frequentato'), findsOneWidget);
    expect(find.text('Esselunga'), findsOneWidget);
    expect(find.text('3 volte, 90,00 €'), findsOneWidget);
    expect(find.text('Il tuo ${adesso.year + 1}'), findsOneWidget);
    expect(find.textContaining('in 12 mesi ti restano'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets(
    'e se: un affitto più caro, una spesa grande e il part-time',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(900, 2600);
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
        // due mesi interi: 2.000 € di entrate e 800 € di spese necessarie; sul conto 2.400 €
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
      // il piano sta nella scheda Risparmi, che si apre su di lui
      await tester.tap(find.widgetWithText(Tab, 'Risparmi'));
      await aspetta(tester, find.text('Dove vanno'));
      await tester.ensureVisible(find.text('E se…'));
      await tester.tap(find.text('E se…'));
      await aspetta(tester, find.text('Prova un esempio'));
      expect(find.text('Ogni mese ti restano'), findsOneWidget);
      expect(find.text('1.200,00 €'), findsWidgets);
      expect(find.text('3,0 mesi'), findsOneWidget);
      expect(find.text('Nessuna spesa classificata come desiderio negli ultimi mesi.'), findsOneWidget);

      await tester.tap(find.text('Affitto +300 €'));
      await tester.pump();
      expect(find.text('Ogni mese ti resterebbero'), findsOneWidget);
      expect(find.text('900,00 €'), findsWidgets);
      expect(find.text('Oggi 1.200,00 € · -300,00 € al mese'), findsOneWidget);
      expect(find.text('Ce la fai: in un anno metteresti da parte 10.800,00 €.'), findsOneWidget);

      await tester.tap(find.text('Spesa di 3.000 €'));
      await tester.pump();
      expect(find.text('0,0 mesi'), findsOneWidget);
      expect(find.textContaining('il fondo emergenza coprirebbe solo 0,0 mesi'), findsOneWidget);
      expect(find.text('7.800,00 €'), findsOneWidget);

      await tester.tap(find.text('Part-time (-30%)'));
      await tester.pump();
      expect(find.text('-600,00 €'), findsOneWidget);
      expect(find.text('Oggi 1.200,00 € · -900,00 € al mese'), findsOneWidget);
      expect(find.text('Ce la fai: in un anno metteresti da parte 600,00 €.'), findsOneWidget);

      await tester.tap(find.text('Azzera'));
      await tester.pump();
      expect(find.text('Ogni mese ti restano'), findsOneWidget);

      // le entrate di un mese normale scritte a mano
      const correggi = 'Non tornano? Scrivi le entrate di un mese normale';
      await tester.ensureVisible(find.text(correggi));
      await tester.tap(find.text(correggi));
      await aspetta(tester, find.text('Entrate di un mese normale'));
      await tester.enterText(find.widgetWithText(TextField, 'Importo al mese (€)'), '2500');
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.text('Le entrate di un mese normale le hai scritte tu: cambia'));
      expect(find.text('1.700,00 €'), findsWidgets);
      expect(await tester.runAsync(() => archivio.pianoRisparmio.entrateAbitualiScritte()), 250000);

      // dal lordo al netto: nel dialogo delle entrate e come ipotesi del simulatore
      const cambia = 'Le entrate di un mese normale le hai scritte tu: cambia';
      await tester.ensureVisible(find.text(cambia));
      await tester.tap(find.text(cambia));
      await aspetta(tester, find.text('Dal lordo'));
      await tester.tap(find.text('Dal lordo'));
      await aspetta(tester, find.text('Stipendio: dal lordo al netto'));
      await tester.enterText(find.widgetWithText(TextField, 'Retribuzione annua lorda, RAL (€)'), '30000');
      await tester.pump();
      // RAL 30.000 in 13 mensilita', addizionali al 2%: 1.805,88 € al mese
      expect(find.text('Netto al mese: circa 1.805,88 €'), findsOneWidget);
      expect(find.text('Taglio del cuneo: ulteriore detrazione'), findsOneWidget);
      expect(find.textContaining('IRPEF al 23% fino a 28.000 €, 33% fino a 50.000 €, 43% oltre'), findsOneWidget);
      await tester.tap(find.text('Usa questo netto'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Importo al mese (€)'), findsOneWidget);
      expect(
        (tester.widget(find.widgetWithText(TextField, 'Importo al mese (€)')) as TextField).controller!.text,
        '1.805,88',
      );
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();

      const nuovoStipendio = 'Nuovo stipendio? Dal lordo al netto';
      await tester.ensureVisible(find.text(nuovoStipendio));
      await tester.tap(find.text(nuovoStipendio));
      await aspetta(tester, find.text('Stipendio: dal lordo al netto'));
      // dal netto al lordo: 1.800 € al mese chiedono una RAL di circa 29.900 €
      await tester.tap(find.text('Scrivo il netto al mese'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'Netto al mese (€)'), '1800');
      await tester.pump();
      expect(find.textContaining('Serve una RAL di circa 29.'), findsOneWidget);
      await tester.tap(find.text('Usa questo netto'));
      await tester.pumpAndSettle();
      // l'ipotesi del simulatore: il nuovo netto (circa 1.800 €) meno le entrate di oggi (2.500 €);
      // oggi restano 2.500 - 800 = 1.700 € al mese
      expect(find.textContaining('Oggi 1.700,00 € · -'), findsOneWidget);
      expect(find.text('Ogni mese ti resterebbero'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets('ISEE: se l\'anno scorso non ha conti si apre sull\'ultimo anno che li ha', (tester) async {
    final adesso = DateTime.now();
    await tester.runAsync(() async {
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      final personale = await archivio.creaSpazioCondiviso('Coppia');
      await archivio.creaConto(
        spaceId: personale,
        nome: 'Revolut',
        tipo: 'corrente',
        saldoInizialeCent: 100000,
        dataSaldoIniziale: DateTime(adesso.year, 1, 15),
      );
    });
    await tester.pumpWidget(app(home: const PaginaGiacenze()));
    await aspetta(tester, find.text('Per l\'ISEE ${adesso.year + 2}'));
    expect(find.text('Per l\'ISEE ${adesso.year + 2}'), findsOneWidget);
    expect(find.text('${adesso.year - 1}'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quanto posso spendere e previsione con fascia e mese scorso', (tester) async {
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
        saldoInizialeCent: 250000,
        dataSaldoIniziale: DateTime(oggi.year, oggi.month - 4, 1),
      );
      // spese di tutti i giorni negli ultimi tre mesi: 20 € ogni tre giorni
      for (var g = 90; g >= 1; g -= 3) {
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 2000,
          data: DateTime(oggi.year, oggi.month, oggi.day - g),
          descrizione: 'Spesa',
        );
      }
      await archivio.scadenze.salva(
        spaceId: coppia,
        tipo: 'affitto',
        nome: 'Affitto',
        importoCent: -60000,
        importoStimato: false,
        frequenza: Frequenza.mensile,
        inizio: DateTime(oggi.year, oggi.month, oggi.day + 2),
        accountId: conto,
      );
    });

    await tester.pumpWidget(app(home: const PaginaSpendibile()));
    await aspetta(tester, find.text('Scadenze contate'));
    expect(find.textContaining('Puoi spendere'), findsOneWidget);
    expect(find.textContaining('fino a fine mese'), findsWidgets);
    expect(find.text('Affitto'), findsOneWidget);
    expect(find.textContaining('al giorno per'), findsOneWidget);
    expect(find.text('Come si calcola'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(app(home: const PrevisioneFineMese()));
    await aspetta(tester, find.text('Il mese giorno per giorno'));
    await aspetta(tester, find.textContaining('Com\'è andata a'));
    expect(find.textContaining('Di solito tra'), findsOneWidget);
    expect(find.text('Di solito'), findsOneWidget); // la legenda della fascia
    expect(find.textContaining('Com\'è andata a'), findsOneWidget);
    expect(find.textContaining('la previsione diceva'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });

  testWidgets('salute: sette indicatori e punteggio dei mesi passati', (tester) async {
    tester.view.physicalSize = const Size(600, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    final oggi = DateTime.now();
    final scorso = DateTime(oggi.year, oggi.month - 1);
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      final conto = await archivio.creaConto(
        spaceId: coppia,
        nome: 'Cointestato',
        tipo: 'corrente',
        saldoInizialeCent: 300000,
        dataSaldoIniziale: DateTime(oggi.year, oggi.month - 4, 1),
      );
      for (var i = 1; i <= 3; i++) {
        await archivio.creaMovimento(
          accountId: conto,
          entrata: true,
          importoCent: 200000,
          data: DateTime(oggi.year, oggi.month - i, 27),
          descrizione: 'Stipendio',
        );
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 150000,
          data: DateTime(oggi.year, oggi.month - i, 3),
          descrizione: 'Spese',
        );
      }
      await db.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
        'salute_storico',
        '{"${scorso.year}-${scorso.month.toString().padLeft(2, '0')}": 61}',
      ]);
    });

    await tester.pumpWidget(app(home: const PaginaSalute()));
    await aspetta(tester, find.text('Il punteggio negli ultimi mesi'));
    for (final nome in [
      'Quanto risparmi',
      'Fondo emergenza',
      'Spese fisse',
      'Mesi in rosso',
      'Debiti',
      'Spese regolari',
      'Prossime scadenze',
    ]) {
      expect(find.text(nome), findsWidgets, reason: nome);
    }
    expect(find.textContaining('dal mese scorso'), findsOneWidget);
    expect(find.text('Nessuna scadenza da pagare nei prossimi 30 giorni.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });

  testWidgets('salute: fondo emergenza su misura dalle quattro domande', (tester) async {
    tester.view.physicalSize = const Size(600, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    final oggi = DateTime.now();
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      final conto = await archivio.creaConto(
        spaceId: coppia,
        nome: 'Cointestato',
        tipo: 'corrente',
        saldoInizialeCent: 300000,
        dataSaldoIniziale: DateTime(oggi.year, oggi.month - 4, 1),
      );
      for (var i = 1; i <= 3; i++) {
        await archivio.creaMovimento(
          accountId: conto,
          entrata: true,
          importoCent: 200000,
          data: DateTime(oggi.year, oggi.month - i, 27),
          descrizione: 'Stipendio',
        );
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 150000,
          data: DateTime(oggi.year, oggi.month - i, 3),
          descrizione: 'Spese',
        );
      }
    });

    await tester.pumpWidget(app(home: const PaginaSalute()));
    await aspetta(tester, find.text('Quanti mesi servono a te?'));
    expect(find.textContaining('L\'ideale è tra 3 e 6 mesi.'), findsOneWidget);
    expect(find.text('Obiettivo 6 mesi'), findsOneWidget);
    await tester.tap(find.text('Quanti mesi servono a te?'));
    await aspetta(tester, find.text('Fondo emergenza su misura'));
    expect(find.text('Senza risposte: tra 3 e 6 mesi'), findsOneWidget);
    // entrate non garantite, un reddito solo, persone a carico: 3 + 3 + 1 + 1 = 8
    final no = find.widgetWithText(ButtonSegment<bool>, 'No');
    expect(no, findsNothing); // i segmenti non sono widget: si tocca il testo
    final risposteNo = find.text('No');
    await tester.tap(risposteNo.at(0));
    await tester.pump();
    await tester.tap(risposteNo.at(1));
    await tester.pump();
    await tester.tap(find.text('Sì').at(2));
    await tester.pump();
    expect(find.text('Per te: 8 mesi di spese essenziali'), findsOneWidget);
    expect(find.textContaining('+3 mesi'), findsOneWidget);
    expect(find.textContaining('Un solo reddito in casa'), findsOneWidget);
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.textContaining('Per la tua situazione l\'ideale sono 8 mesi.'));
    expect(find.text('Obiettivo su misura: 8 mesi'), findsOneWidget);
    expect(find.text('Cambia le risposte'), findsOneWidget);
    final salvato = await leggi(tester, () => archivio.fondoEmergenza.profilo());
    expect(salvato.lavoroStabile, isFalse);
    expect(salvato.dueRedditi, isFalse);
    expect(salvato.personeACarico, isTrue);
    expect(salvato.speseFissePesanti, isNull);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });

  testWidgets('conto deposito: il piano conviene? e dove arriva fra 1, 3, 5 e 10 anni', (tester) async {
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    final adesso = DateTime.now();
    late String deposito;
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      deposito = await archivio.creaConto(
        spaceId: coppia,
        nome: 'Deposito',
        tipo: 'risparmio',
        saldoInizialeCent: 1000000,
        dataSaldoIniziale: DateTime(adesso.year, adesso.month, adesso.day - 2),
      );
      await archivio.interessiDeposito.salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
    });

    await tester.pumpWidget(app(home: PaginaContoDeposito(contoId: deposito)));
    await aspetta(tester, find.text('Il piano Metal conviene?'));
    // cointestato: Metal 2,50% unico contro Standard 1,50%: con 10.000 € non si ripaga, servono 26.000 €
    expect(find.textContaining('ma costa 191,88 €'), findsOneWidget);
    expect(find.textContaining('servono almeno 26.000,00 € sul deposito'), findsOneWidget);
    expect(find.text('Metal (il tuo)'), findsOneWidget);
    expect(find.text('Standard'), findsOneWidget);
    expect(find.textContaining('Rendimento reale del tuo deposito'), findsOneWidget);
    // proiezione con il saldo di oggi e l'inflazione scelta
    expect(find.text('Fra 1, 3, 5 e 10 anni'), findsOneWidget);
    expect(find.text('10 anni'), findsOneWidget);
    expect(find.text('Versamento al mese'), findsOneWidget);
    await tester.tap(find.textContaining('ultimo dato ISTAT'));
    await tester.pump();
    expect(find.textContaining('tolta l\'inflazione del 5,5%'), findsOneWidget);
    expect(find.textContaining('perdono potere d\'acquisto'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });

  testWidgets('mutuo: piano alla francese, prossima rata, estinzione anticipata e simulatore', (tester) async {
    tester.view.physicalSize = const Size(900, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    final adesso = DateTime.now();
    late String mutuo;
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      mutuo = await archivio.creaConto(
        spaceId: coppia,
        nome: 'Mutuo casa',
        tipo: 'prestito',
        saldoInizialeCent: -9000000,
        dataSaldoIniziale: DateTime(adesso.year, adesso.month, adesso.day - 2),
      );
      // 100.000 € al 3% per 20 anni, prima rata il 1° di questo mese tre anni fa: 37 rate pagate
      await archivio.mutui.salva(
        mutuo,
        ImpostazioniMutuo(
          importoCent: 10000000,
          tassoAnnuo: 3,
          mesi: 240,
          primaRata: DateTime(adesso.year - 3, adesso.month, 1),
        ),
      );
    });

    await tester.pumpWidget(app(home: PaginaMutuo(contoId: mutuo)));
    await aspetta(tester, find.text('La prossima rata'));
    expect(find.text('Quanto devi ancora'), findsOneWidget);
    expect(find.text('90.000,00 €'), findsOneWidget);
    expect(find.text('554,60 €'), findsWidgets); // la rata, e la prossima rata
    expect(find.text('203 su 240'), findsOneWidget);
    expect(find.textContaining('TAN 3,00%'), findsOneWidget);
    expect(find.textContaining('TAEG'), findsWidgets);
    // il conto segna 90.000 ma il piano dopo 37 rate dice circa 88.000: si puo' allineare
    expect(find.textContaining('Il conto segna 90.000,00 €, il piano dice'), findsOneWidget);
    expect(find.text('Allinea'), findsOneWidget);
    expect(find.text('Estinguere prima conviene?'), findsOneWidget);
    expect(find.textContaining('Interessi che non paghi più'), findsOneWidget);
    // senza depositi con interessi, estinguere conviene sempre
    expect(find.textContaining('Conviene estinguere'), findsOneWidget);
    expect(find.text('Il piano anno per anno'), findsOneWidget);
    expect(find.text('${adesso.year - 3}'), findsOneWidget);
    expect(find.textContaining('In tutto restituisci 133.1'), findsOneWidget);
    // il dialogo del piano riparte dai valori salvati
    await tester.tap(find.widgetWithText(TextButton, 'Piano del prestito'));
    await tester.pumpAndSettle();
    expect(find.text('Il piano di Mutuo casa'), findsOneWidget);
    expect(find.textContaining('554,60 € al mese per 240 rate'), findsOneWidget);
    expect(find.text('Togli il piano'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await chiudi(tester);

    // il simulatore di un prestito nuovo: 150.000 € al 3,2% per 25 anni con 2.000 € di entrate
    int? rataScelta;
    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => rataScelta = await apriSimulatoreMutuo(context, entrateMensiliCent: 200000),
              child: const Text('Apri'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    expect(find.text('Un mutuo o un prestito: quanto costa?'), findsOneWidget);
    final rata = rataFrancese(15000000, 3.2, 300);
    expect(find.text(formattaEuro(rata)), findsOneWidget);
    expect(find.textContaining('delle tue entrate di un mese normale (2.000,00 €): eccessiva'), findsOneWidget);
    expect(find.textContaining('potresti chiedere fino a'), findsOneWidget);
    await tester.tap(find.text('Usa questa rata'));
    await tester.pumpAndSettle();
    expect(rataScelta, rata);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });

  testWidgets('investimenti: conto titoli con posizioni, imposte stimate, vendita e conto allineato', (tester) async {
    tester.view.physicalSize = const Size(900, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    final adesso = DateTime.now();
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    late String titoli;
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      await archivio.creaConto(
        spaceId: coppia,
        nome: 'Conto corrente',
        tipo: 'corrente',
        saldoInizialeCent: 1000000,
        dataSaldoIniziale: DateTime(oggi.year, oggi.month, oggi.day - 2),
      );
      titoli = await archivio.creaConto(
        spaceId: coppia,
        nome: 'Conto titoli',
        tipo: 'investimenti',
        dataSaldoIniziale: DateTime(oggi.year, oggi.month, oggi.day - 2),
      );
      // 50 quote a 80 € che oggi valgono 100 €, e 2.000 € nominali di BTP a 98 che quotano 101
      await archivio.investimenti.salva(titoli, [
        Posizione(
          id: 'etf',
          nome: 'ETF Mondo',
          tipo: TipoStrumento.etf,
          codice: 'IE00B4L5Y983',
          quantita: 50,
          prezzoCaricoCent: 8000,
          prezzoCent: 10000,
          dataPrezzo: oggi,
          dataAcquisto: DateTime(oggi.year - 2, oggi.month, oggi.day),
        ),
        Posizione(
          id: 'btp',
          nome: 'BTP 2030',
          tipo: TipoStrumento.titoloStato,
          quantita: 2000,
          prezzoCaricoCent: 98,
          prezzoCent: 101,
          dataPrezzo: DateTime(oggi.year, oggi.month, oggi.day - 45),
          cedoleCent: 6000,
        ),
      ]);
    });
    // salvando le posizioni il conto viene portato al loro valore: 5.000 + 2.020
    var conti = await leggi(tester, () => archivio.conti().first);
    expect(conti.singleWhere((c) => c.id == titoli).saldoCent, 702000);

    await tester.pumpWidget(app(home: PaginaInvestimenti(contoId: titoli)));
    await aspetta(tester, find.text('Le posizioni'));
    expect(find.text('Quanto vale oggi'), findsOneWidget);
    expect(find.text('7.020,00 €'), findsOneWidget);
    expect(find.text('Investito'), findsOneWidget);
    expect(find.text('5.960,00 €'), findsOneWidget);
    expect(find.text('Guadagno'), findsOneWidget);
    expect(find.text('+1.120,00 €'), findsOneWidget); // 1.060 di plusvalenza + 60 di cedole
    expect(find.textContaining('+18,8% sull\'investito'), findsOneWidget);
    // imposte: 26% di 1.000 € sull'ETF + 12,5% di 60 € sul BTP = 267,50 €
    expect(find.text('6.752,50 €'), findsOneWidget);
    expect(find.textContaining('tolte 267,50 € di imposte stimate'), findsOneWidget);
    expect(find.text('Rendimento annuo'), findsOneWidget);
    expect(find.textContaining('Il prezzo di BTP 2030 ha più di 30 giorni'), findsOneWidget);
    expect(find.text('ETF Mondo'), findsOneWidget);
    expect(find.textContaining('50 × 100,00 €'), findsOneWidget);
    expect(find.textContaining('ETF · 71,2% · 5.000,00 €'), findsOneWidget);
    expect(find.textContaining('Titolo di Stato · 28,8% · 2.020,00 €'), findsOneWidget);
    expect(find.textContaining('ETF Mondo, è il 71% del portafoglio'), findsOneWidget);
    expect(find.textContaining('è il 41,2% del tuo patrimonio netto (17.020,00 €)'), findsOneWidget);
    expect(find.textContaining('circa 14,04 € l\'anno'), findsOneWidget);
    expect(find.textContaining('non consigli di investimento'), findsOneWidget);

    // vendo 20 quote dell'ETF a 110 €: plusvalenza 600 €, imposta 156 €
    await tester.tap(find.text('ETF Mondo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ho venduto'));
    await tester.pumpAndSettle();
    expect(find.text('Ho venduto ETF Mondo'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Quantità venduta'), '20');
    await tester.enterText(find.widgetWithText(TextField, 'Prezzo di vendita per unità (€)'), '110');
    await tester.pump();
    expect(find.text('Plusvalenza'), findsOneWidget);
    expect(find.text('+600,00 €'), findsOneWidget);
    expect(find.text('Imposta (26%)'), findsOneWidget);
    expect(find.text('156,00 €'), findsOneWidget);
    expect(find.text('2.044,00 €'), findsOneWidget);
    expect(find.textContaining('Restano 30 unità'), findsOneWidget);
    await tester.tap(find.text('Registra'));
    await aspetta(tester, find.textContaining('30 × 110,00 €'));
    expect(find.text('5.320,00 €'), findsOneWidget); // 3.300 + 2.020
    conti = await leggi(tester, () => archivio.conti().first);
    expect(conti.singleWhere((c) => c.id == titoli).saldoCent, 532000);

    // una posizione nuova in perdita: 0,02 bitcoin comprati a 90.000 € che valgono 80.000 €
    await tester.tap(find.widgetWithText(TextButton, 'Aggiungi posizione'));
    await tester.pumpAndSettle();
    expect(find.text('Nuova posizione'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Bitcoin');
    await tester.tap(find.byType(DropdownButtonFormField<TipoStrumento>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cripto').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Quantità'), '0,02');
    await tester.enterText(find.widgetWithText(TextField, 'Prezzo medio di carico (€)'), '90000');
    await tester.enterText(find.widgetWithText(TextField, 'Prezzo di oggi (€)'), '80000');
    await tester.pump();
    expect(find.textContaining('Vale 1.600,00 €, investiti 1.800,00 €: -200,00 €'), findsOneWidget);
    await tester.tap(find.text('Salva'));
    await aspettaCheSparisca(tester, find.text('Nuova posizione'));
    await aspetta(tester, find.textContaining('Cripto · '));
    expect(find.textContaining('Cripto · 23,1% · 1.600,00 €'), findsOneWidget);
    expect(find.text('6.920,00 €'), findsOneWidget);
    expect(find.textContaining('-200,00 €'), findsWidgets);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });

  testWidgets('contanti: saldo disponibile, prelievo, prestito in contanti e reso', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    final adesso = DateTime.now();
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    late String contanti;
    await tester.runAsync(() async {
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      await archivio.creaConto(
        spaceId: coppia,
        nome: 'Conto corrente',
        tipo: 'corrente',
        saldoInizialeCent: 100000,
        dataSaldoIniziale: DateTime(oggi.year, oggi.month, oggi.day - 2),
      );
      contanti = await archivio.creaConto(
        spaceId: coppia,
        nome: 'Portafoglio',
        tipo: 'contanti',
        saldoInizialeCent: 5000,
        dataSaldoIniziale: DateTime(oggi.year, oggi.month, oggi.day - 2),
      );
    });

    await tester.pumpWidget(app(home: PaginaContanti(contoId: contanti)));
    await aspetta(tester, find.text('Contanti disponibili'));
    expect(find.text('50,00 €'), findsOneWidget);
    expect(find.textContaining('Nessun prestito in contanti aperto'), findsOneWidget);
    // niente prestiti aperti: "Reso" non si puo' premere
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Reso')).onPressed, isNull);

    // prelievo di 100 € dal conto corrente
    await tester.tap(find.text('Prelievo'));
    await tester.pumpAndSettle();
    expect(find.text('Conto corrente · 1.000,00 €'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Importo (€)'), '100');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('150,00 €'));
    expect(find.textContaining('Prelievo dal conto'), findsOneWidget);
    expect(find.text('+100,00 €'), findsOneWidget);
    expect(find.text('di cui prelievi 100,00 €'), findsOneWidget);
    final corrente = await leggi(tester, () => archivio.conti().first);
    expect(corrente.singleWhere((c) => c.nome == 'Conto corrente').saldoCent, 90000);

    // 40 € prestati a un amico: escono dal portafoglio e finiscono in Amici e rimborsi
    await tester.tap(find.text('Prestito'));
    // la finestra si apre dopo aver letto i nomi gia' usati
    await aspetta(tester, find.text('Prestito in contanti'));
    await tester.enterText(find.widgetWithText(TextField, 'A chi'), 'Luca');
    await tester.enterText(find.widgetWithText(TextField, 'Importo (€)'), '40');
    await tester.enterText(find.widgetWithText(TextField, 'Per cosa (facoltativo)'), 'Cena');
    await tester.tap(find.text('Salva'));
    await aspettaCheSparisca(tester, find.text('Prestito in contanti'));
    await aspetta(tester, find.text('110,00 €'));
    expect(find.text('Prestati in contanti'), findsOneWidget);
    // nel riquadro e nella riga del prestito
    expect(find.text('40,00 €'), findsNWidgets(2));
    expect(find.text('Luca'), findsOneWidget);
    expect(find.text('Prestito a Luca'), findsOneWidget);
    var prestiti = await leggi(tester, () => archivio.amici.elenco());
    expect(prestiti, hasLength(1));
    expect(prestiti.single.importoCent, 4000);
    expect(prestiti.single.transactionId, isNotNull);
    expect(prestiti.single.descrizione, 'Cena');
    expect(prestiti.single.promemoria, DateTime(oggi.year, oggi.month, oggi.day + 7));

    // tornati tutti: rientrano nel portafoglio e la voce si chiude
    await tester.tap(find.text('Luca'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Me li ha resi tutti'));
    await aspetta(tester, find.text('150,00 €'));
    expect(find.textContaining('Nessun prestito in contanti aperto'), findsOneWidget);
    expect(find.text('Prestati in contanti'), findsNothing);
    expect(find.text('Restituzione da Luca'), findsOneWidget);
    prestiti = await leggi(tester, () => archivio.amici.elenco());
    expect(prestiti.single.restituitoCent, 4000);
    expect(prestiti.single.aperto, isFalse);
    expect(prestiti.single.saldatoIl, oggi);
    // prelievo e prestiti non sono spese ne' entrate: le uscite del mese restano a zero
    expect(find.text('0,00 €'), findsOneWidget);

    // ho contato i contanti: 148 € -> correzione di -2 €
    await tester.tap(find.widgetWithText(TextButton, 'Ho contato i contanti'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Nel portafoglio ci sono (€)'), '148');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('148,00 €'));
    expect(find.text('Conteggio dei contanti'), findsOneWidget);
    expect(find.text('-2,00 €'), findsOneWidget);
  });

  testWidgets('stagionalita: in Analisi > Anno i mesi dell\'anno in cui si spende di piu\'', (tester) async {
    tester.view.physicalSize = const Size(900, 3600);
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
        saldoInizialeCent: 500000,
        dataSaldoIniziale: DateTime(oggi.year, oggi.month - 13, 1),
      );
      // dodici mesi interi prima di questo: 800 € al mese, e 600 € in piu' nello stesso mese di un anno fa
      for (var i = 12; i >= 1; i--) {
        final m = DateTime(oggi.year, oggi.month - i, 2);
        await archivio.creaMovimento(
          accountId: conto,
          entrata: true,
          importoCent: 150000,
          data: m,
          descrizione: 'Stipendio',
        );
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 80000,
          data: m,
          descrizione: 'Spesa',
        );
        if (i == 12) {
          await archivio.creaMovimento(
            accountId: conto,
            entrata: false,
            importoCent: 60000,
            data: DateTime(m.year, m.month, 20),
            descrizione: 'Regali',
          );
        }
      }
    });

    await tester.pumpWidget(app(home: Analisi(oggi: oggi)));
    await aspetta(tester, find.text('Questo mese'));
    await tester.tap(find.text('Anno'));
    await aspetta(tester, find.text('Com\'è fatto il tuo anno'));
    expect(find.textContaining('su 12 mesi: un mese normale costa 850,00 €'), findsOneWidget);
    final nome = nomeMese(oggi.month);
    expect(find.textContaining('${nome[0].toUpperCase()}${nome.substring(1)}: +550,00 €'), findsOneWidget);
    expect(find.textContaining('Ogni mese è stato visto una volta sola'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });
}
