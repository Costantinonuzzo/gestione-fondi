// Schermate meno usate (regole di coppia, garanzie, scontrini, avvisi e inviti
// del profilo): prima erano coperte poco o niente.
import 'package:gestione_fondi/comune/formati.dart' show data, euro;
import 'package:gestione_fondi/schermate/garanzie.dart';
import 'package:gestione_fondi/schermate/profilo.dart';
import 'package:gestione_fondi/schermate/regole_coppia.dart';
import 'package:gestione_fondi/schermate/scontrini.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthFlowType;

import 'aiuti/server_finto.dart';
import 'aiuti/tutto_schermo.dart';

const _utente = '11111111-1111-1111-1111-111111111111';
const _personale = '99999999-0000-0000-0000-000000000001';

DateTime _oggi() {
  final o = DateTime.now();
  return DateTime(o.year, o.month, o.day);
}

/// Lo spazio personale come lo crea il server alla registrazione.
Future<void> _spazioPersonale() => db.execute(
  "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
  [_personale, _utente],
);

void main() {
  preparaBanco();

  testWidgets('regole di coppia: controlli, regola per testo e per scadenza, eliminazione', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => _utente);
    late String coppia;
    await tester.runAsync(() async {
      coppia = await archivio.creaSpazioCondiviso('Coppia');
      await archivio.scadenze.salva(
        spaceId: coppia,
        tipo: 'uscita',
        nome: 'Affitto',
        importoCent: -65000,
        importoStimato: false,
        frequenza: Frequenza.mensile,
        inizio: DateTime(2026, 1, 5),
      );
    });

    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: ListView(children: [RegoleCoppia(spaceId: coppia)]),
        ),
      ),
    );
    await aspetta(tester, find.text('Spese di coppia automatiche'));

    // senza categoria non salva
    await tester.tap(find.text('Aggiungi regola'));
    await aspetta(tester, find.text('Nuova regola'));
    await tester.tap(find.text('Salva'));
    await tester.pump();
    expect(find.text('Scegli la categoria'), findsOneWidget);

    // per testo: almeno 3 lettere
    await tester.tap(find.text('Testo'));
    await tester.pump();
    expect(find.text('Scegli la categoria'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'La descrizione contiene'), 'ab');
    await tester.tap(find.text('Salva'));
    await tester.pump();
    expect(find.text('Scrivi almeno 3 lettere'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'La descrizione contiene'), ' esselunga ');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('Descrizione con "esselunga"'));
    expect(find.text('Descrizione con "esselunga"'), findsOneWidget);
    expect(find.text('Regola salvata'), findsOneWidget);

    // per scadenza: va scelta dall'elenco delle uscite
    await tester.tap(find.text('Aggiungi regola'));
    await aspetta(tester, find.text('Nuova regola'));
    await tester.tap(find.text('Scadenza'));
    await tester.pump();
    await tester.tap(find.text('Salva'));
    await tester.pump();
    expect(find.text('Scegli la scadenza'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Affitto ·').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('Scadenza: Affitto'));
    expect(find.text('Scadenza: Affitto'), findsOneWidget);

    final regole = await leggi(tester, () => db.getAll('SELECT nome FROM rules ORDER BY nome'));
    expect(regole.map((r) => r['nome']), ['Spese di coppia: Affitto', 'Spese di coppia: esselunga']);

    // Annulla non salva niente
    await tester.tap(find.text('Aggiungi regola'));
    await aspetta(tester, find.text('Nuova regola'));
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Nuova regola'), findsNothing);

    await tester.tap(find.byTooltip('Togli la regola').first);
    await aspettaCheSparisca(tester, find.text('Descrizione con "esselunga"'));
    expect(find.byTooltip('Togli la regola'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets('regole di coppia: una spesa personale gia\' presente diventa di coppia', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => _utente);
    late String coppia;
    await tester.runAsync(() async {
      await _spazioPersonale();
      coppia = await archivio.creaSpazioCondiviso('Coppia');
      await db.execute(
        "INSERT INTO space_members (id, space_id, user_id, ruolo, created_at) VALUES ('m1', ?, ?, 'owner', '2026-01-01')",
        [coppia, _utente],
      );
      final mio = await archivio.creaConto(spaceId: _personale, nome: 'Personale', tipo: 'corrente');
      await archivio.creaMovimento(
        accountId: mio,
        entrata: false,
        importoCent: 4520,
        data: _oggi(),
        descrizione: 'ESSELUNGA MILANO',
      );
    });

    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: ListView(children: [RegoleCoppia(spaceId: coppia)]),
        ),
      ),
    );
    await aspetta(tester, find.text('Aggiungi regola'));
    await tester.tap(find.text('Aggiungi regola'));
    await aspetta(tester, find.text('Nuova regola'));
    await tester.tap(find.text('Testo'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'La descrizione contiene'), 'esselunga');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.textContaining('come di coppia'));
    expect(find.text('Regola salvata: 1 spesa segnata come di coppia'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets('garanzie: elenco per stato, nuova, modifica ed eliminazione', (tester) async {
    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => _utente);
    final oggi = _oggi();
    await tester.runAsync(() async {
      await _spazioPersonale();
      final g = archivio.garanzie;
      await g.aggiungi(
        spaceId: _personale,
        prodotto: 'Telefono',
        negozio: 'Negozio Esempio',
        dataAcquisto: oggi.subtract(const Duration(days: 700)),
        scadenza: oggi.add(const Duration(days: 10)),
      );
      await g.aggiungi(
        spaceId: _personale,
        prodotto: 'Frigorifero',
        dataAcquisto: oggi.subtract(const Duration(days: 30)),
        scadenza: oggi.add(const Duration(days: 700)),
      );
      await g.aggiungi(
        spaceId: _personale,
        prodotto: 'Vecchio forno',
        dataAcquisto: DateTime(2020, 3, 1),
        scadenza: DateTime(2022, 3, 1),
      );
    });

    // il riquadro del cruscotto avvisa e apre la pagina
    await tester.pumpWidget(app(home: const Scaffold(body: RiquadroGaranzie())));
    await aspetta(tester, find.text('Una garanzia sta per scadere'));
    expect(find.text('Telefono: scade tra 10 giorni (${data(oggi.add(const Duration(days: 10)))})'), findsOneWidget);
    await tester.tap(find.text('Una garanzia sta per scadere'));
    await aspetta(tester, find.text('Stanno per scadere'));

    expect(find.text('Valide'), findsOneWidget);
    expect(find.text('Scadute (1)'), findsOneWidget);
    expect(
      find.text('Negozio Esempio · comprato il ${data(oggi.subtract(const Duration(days: 700)))}'),
      findsOneWidget,
    );
    expect(find.text('Vecchio forno'), findsNothing);
    await tester.tap(find.text('Scadute (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Vecchio forno'), findsOneWidget);
    expect(find.text('Scaduta il ${data(DateTime(2022, 3, 1))}'), findsOneWidget);

    // nuova: serve il prodotto; la durata cambia la scadenza
    await tester.tap(find.text('Aggiungi'));
    await aspetta(tester, find.text('Nuova garanzia'));
    await tester.tap(find.text('Salva'));
    await tester.pump();
    expect(find.text('Scrivi che prodotto è'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Prodotto'), 'Lavatrice');
    await tester.enterText(find.widgetWithText(TextField, 'Note'), 'Seriale 123');
    await tester.tap(find.text('24 mesi (garanzia legale)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('36 mesi').last);
    await tester.pumpAndSettle();
    expect(find.text(data(scadenzaGaranzia(oggi, mesi: 36))), findsOneWidget);
    await tester.tap(find.text('Salva'));
    await aspettaCheSparisca(tester, find.text('Nuova garanzia'));
    await aspetta(tester, find.text('Lavatrice'));
    final nuova = await leggi(
      tester,
      () => db.get("SELECT scadenza, note, space_id FROM warranties WHERE prodotto = 'Lavatrice'"),
    );
    expect(nuova['note'], 'Seriale 123');
    expect(nuova['space_id'], _personale);
    expect(DateTime.parse(nuova['scadenza'] as String), scadenzaGaranzia(oggi, mesi: 36));

    // modifica toccando la scheda
    await tester.tap(find.text('Frigorifero'));
    await aspetta(tester, find.text('Garanzia'));
    await tester.enterText(find.widgetWithText(TextField, 'Prodotto'), 'Frigorifero combinato');
    await tester.tap(find.text('Salva'));
    await aspettaCheSparisca(tester, find.byType(AlertDialog));
    await aspetta(tester, find.text('Frigorifero combinato'));
    expect(find.text('Frigorifero combinato'), findsOneWidget);

    // modifica dal menu, poi annulla
    await tester.tap(find.byTooltip('Azioni').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modifica'));
    await aspetta(tester, find.text('Garanzia'));
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();

    // eliminazione con conferma (prima annullata)
    await tester.tap(find.byTooltip('Azioni').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminare questa garanzia?'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Telefono'), findsOneWidget);
    await tester.tap(find.byTooltip('Azioni').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Elimina'));
    await aspettaCheSparisca(tester, find.text('Telefono'));
    expect(find.text('Telefono'), findsNothing);
    expect(find.text('Stanno per scadere'), findsNothing);
    await chiudi(tester);
  });

  testWidgets('garanzie: pagina vuota, proposta da un acquisto e garanzia dal movimento', (tester) async {
    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => _utente);
    late VoceMovimento m;
    await tester.runAsync(() async {
      await _spazioPersonale();
      final conto = await archivio.creaConto(spaceId: _personale, nome: 'Personale', tipo: 'corrente');
      final id = await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 89900,
        data: _oggi().subtract(const Duration(days: 3)),
        descrizione: 'Elettronica Esempio',
      );
      m = (await archivio.movimento(id))!;
    });

    await tester.pumpWidget(app(home: const PaginaGaranzie()));
    await aspetta(tester, find.textContaining('Nessuna garanzia segnata'));
    expect(find.textContaining('Nessuna garanzia segnata'), findsOneWidget);
    await chiudi(tester);

    // nella scheda del movimento
    await tester.pumpWidget(
      app(
        home: Scaffold(body: SezioneGaranzia(m: m)),
      ),
    );
    await aspetta(tester, find.text('Ha una garanzia'));
    await tester.tap(find.text('Ha una garanzia'));
    await aspetta(tester, find.text('Nuova garanzia'));
    expect(find.text('Collegata al movimento: lo scontrino resta lì.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Elettronica Esempio'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Prodotto'), 'Portatile');
    await tester.tap(find.text('Salva'));
    await aspetta(tester, find.text('Garanzia: Portatile'));
    expect(find.text('Garanzia segnata: ti avviso un mese prima della scadenza'), findsOneWidget);
    final collegata = await leggi(tester, () => db.get('SELECT transaction_id FROM warranties'));
    expect(collegata['transaction_id'], m.id);

    await tester.tap(find.text('Modifica'));
    await aspetta(tester, find.text('Garanzia'));
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    await chiudi(tester);
  });

  testWidgets('scontrini: miniatura, PDF a tutto schermo ed eliminazione con conferma', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => _utente);
    final scontrini = ArchivioScontrini(db, cartella: Directory('${cartella.path}/scontrini'));
    late VoceMovimento m;
    await tester.runAsync(() async {
      await _spazioPersonale();
      final conto = await archivio.creaConto(spaceId: _personale, nome: 'Personale', tipo: 'corrente');
      final id = await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 1250,
        data: _oggi(),
        descrizione: 'Farmacia',
      );
      m = (await archivio.movimento(id))!;
      await scontrini.aggiungi(
        spaceId: _personale,
        transactionId: id,
        byte: Uint8List.fromList(utf8.encode('%PDF-1.4 finto')),
        estensione: 'PDF',
      );
    });

    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: SezioneScontrini(m: m, scontrini: scontrini),
        ),
      ),
    );
    await aspetta(tester, find.byType(MiniaturaScontrino));
    expect(find.byType(MiniaturaScontrino), findsOneWidget);
    expect(find.text('Dalla galleria'), findsOneWidget);

    await tester.tap(find.byType(MiniaturaScontrino));
    await aspetta(tester, find.text('Apri il PDF'));
    expect(find.text('Scontrino'), findsOneWidget);

    await tester.tap(find.byTooltip('Elimina scontrino'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminare lo scontrino?'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Apri il PDF'), findsOneWidget);

    await tester.tap(find.byTooltip('Elimina scontrino'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Elimina'));
    await aspettaCheSparisca(tester, find.text('Apri il PDF'));
    await aspettaCheSparisca(tester, find.byType(MiniaturaScontrino));
    expect(find.byType(MiniaturaScontrino), findsNothing);
    final rimasti = await leggi(tester, () => db.get('SELECT COUNT(*) AS n FROM attachments WHERE deleted_at IS NULL'));
    expect(rimasti['n'], 0);
    await chiudi(tester);
  });

  testWidgets('scontrini: file mancante sul dispositivo e senza rete', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scontrini = ArchivioScontrini(db, cartella: Directory('${cartella.path}/vuota'));
    const s = Scontrino(
      id: 's1',
      spaceId: _personale,
      transactionId: 't1',
      percorso: '$_personale/t1/s1.jpg',
      mime: 'image/jpeg',
      byte: 10,
      daInviare: false,
    );
    await tester.pumpWidget(
      app(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => apriScontrino(context, s, Future.value(null), scontrini),
              child: const Text('Apri'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Il file non è su questo dispositivo'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets('avvisi: interruttori e soglie salvati sul dispositivo', (tester) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => _utente);
    await tester.pumpWidget(
      app(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => apriAvvisi(context), child: const Text('Apri')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Apri'));
    await aspetta(tester, find.text('Movimenti nuovi'));
    final prima = await leggi(tester, () => archivio.avvisi.soglie());

    for (final voce in [
      'Movimenti nuovi',
      'Possibili addebiti doppi',
      'Budget',
      'Resoconto di coppia',
      'Riepilogo della settimana',
      'Riepilogo del mese',
      'Amici e rimborsi',
      'Garanzie in scadenza',
      'Prima i risparmi',
    ]) {
      await tester.tap(find.text(voce));
      await attendi(tester);
    }
    await tester.tap(
      find.text(prima.spesaGrandeCent == 0 ? 'Mai' : 'Da ${euro(prima.spesaGrandeCent).replaceFirst(',00', '')}').first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Da 500 €').last);
    await attendi(tester);
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(prima.cointestatoCent == 0 ? 'Mai' : 'Da ${euro(prima.cointestatoCent).replaceFirst(',00', '')}').last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mai').last);
    await attendi(tester);

    // i salvataggi vanno in fila: aspetta l'ultimo
    var dopo = await leggi(tester, () => archivio.avvisi.soglie());
    for (var i = 0; i < 20 && dopo.cointestatoCent != 0; i++) {
      await attendi(tester);
      dopo = await leggi(tester, () => archivio.avvisi.soglie());
    }
    expect(dopo.nuoviMovimenti, !prima.nuoviMovimenti);
    expect(dopo.addebitiDoppi, !prima.addebitiDoppi);
    expect(dopo.budget, !prima.budget);
    expect(dopo.resocontoCoppia, !prima.resocontoCoppia);
    expect(dopo.riepilogoSettimana, !prima.riepilogoSettimana);
    expect(dopo.riepilogoMese, !prima.riepilogoMese);
    expect(dopo.amici, !prima.amici);
    expect(dopo.garanzie, !prima.garanzie);
    expect(dopo.risparmi, !prima.risparmi);
    expect(dopo.spesaGrandeCent, 50000);
    expect(dopo.cointestatoCent, 0);
    await chiudi(tester);
  });

  testWidgets('profilo: invito creato dal server, codice copiato, codice ricevuto accettato o rifiutato', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = Archivio(db, utenteId: () => _utente);
    final finto = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = finto);
    late ServerFinto server;
    late SupabaseClient client;
    late Sincronizzazione sinc;
    var accetta = true;
    await tester.runAsync(() async {
      server = await ServerFinto.avvia();
      client = SupabaseClient(
        server.indirizzo,
        'chiave-di-prova',
        authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit),
      );
      sinc = Sincronizzazione(db, client);
      server.gestore = (r) => switch (r.percorso) {
        '/auth/v1/token' => Risposta(200, sessioneFinta(_utente)),
        '/rest/v1/space_invites' => const Risposta(201, {'token': 'codice-di-prova'}),
        '/rest/v1/rpc/accetta_invito' =>
          accetta ? const Risposta(200, 'spazio') : const Risposta(400, {'message': 'Invito scaduto'}),
        _ => const Risposta(404),
      };
      await sinc.accedi('mario@esempio.it', 'segreta');
      await _spazioPersonale();
      await archivio.creaSpazioCondiviso('Casa nostra');
    });
    addTearDown(() async {
      await client.dispose();
      await server.ferma();
    });
    final copiati = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copiati.add((c.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(
      Servizi(
        archivio: archivio,
        sinc: sinc,
        child: const GestioneFondiApp(home: Scaffold(body: Profilo())),
      ),
    );
    await aspetta(tester, find.text('Invita'));

    // email senza @: nessuna richiesta
    await tester.tap(find.text('Invita'));
    await tester.pumpAndSettle();
    expect(find.text('Invita in "Casa nostra"'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'sbagliata');
    await tester.tap(find.text('Crea codice'));
    await attendi(tester);
    expect(server.richieste.where((r) => r.percorso == '/rest/v1/space_invites'), isEmpty);

    await tester.tap(find.text('Invita'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'Anna@Esempio.it');
    await tester.tap(find.text('Crea codice'));
    await aspetta(tester, find.text('Fatto'));
    expect(find.widgetWithText(AlertDialog, 'Codice di invito'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SelectableText && w.data == 'codice-di-prova'), findsOneWidget);
    await tester.tap(find.text('Copia'));
    await tester.pump();
    expect(copiati, ['codice-di-prova']);
    await tester.tap(find.text('Fatto'));
    await tester.pumpAndSettle();
    expect(
      (server.richieste.firstWhere((r) => r.percorso == '/rest/v1/space_invites').json as Map)['email'],
      'anna@esempio.it',
    );

    // codice ricevuto: rifiutato dal server, poi accettato
    accetta = false;
    await tester.enterText(find.widgetWithText(TextField, 'Codice di invito'), 'vecchio');
    await tester.tap(find.text('Entra'));
    await aspetta(tester, find.textContaining('Invito scaduto'));
    expect(find.textContaining('Invito scaduto'), findsOneWidget);
    accetta = true;
    await tester.enterText(find.widgetWithText(TextField, 'Codice di invito'), ' nuovo ');
    await tester.tap(find.text('Entra'));
    await aspetta(tester, find.textContaining('Invito accettato'));
    expect(find.textContaining('Invito accettato'), findsOneWidget);
    expect(find.textContaining('Invito scaduto'), findsNothing);
    expect(server.richieste.last.json, {'p_token': 'nuovo'});
    await chiudi(tester);
  });
}
