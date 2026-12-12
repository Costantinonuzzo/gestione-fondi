import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:gestione_fondi/dati/aggiornamenti.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:gestione_fondi/dati/banca.dart';
import 'package:gestione_fondi/dati/blocco.dart';
import 'package:gestione_fondi/comune/conti.dart';
import 'package:gestione_fondi/comune/grafici.dart';
import 'package:gestione_fondi/dati/coppia.dart';
import 'package:gestione_fondi/dati/interessi_deposito.dart';
import 'package:gestione_fondi/dati/mutui.dart';
import 'package:gestione_fondi/dati/letture.dart';
import 'package:gestione_fondi/dati/lettura_scontrini.dart';
import 'package:gestione_fondi/dati/notifiche.dart';
import 'package:gestione_fondi/dati/registro.dart';
import 'package:gestione_fondi/dati/scadenze.dart';
import 'package:gestione_fondi/dati/schema.dart';
import 'package:gestione_fondi/dati/scontrini.dart';
import 'package:gestione_fondi/dati/segnalazioni.dart';
import 'package:gestione_fondi/dati/servizi.dart';
import 'package:gestione_fondi/dati/sincronizzazione.dart';
import 'package:gestione_fondi/guscio.dart';
import 'package:gestione_fondi/main.dart';
import 'package:gestione_fondi/schermate/backup.dart';
import 'package:gestione_fondi/schermate/banca.dart';
import 'package:gestione_fondi/schermate/banca_chiave.dart'
    show indirizzoPrivacy, indirizzoRitornoPredefinito, indirizzoTermini;
import 'package:gestione_fondi/schermate/benvenuto.dart';
import 'package:gestione_fondi/schermate/calendario.dart';
import 'package:gestione_fondi/schermate/come_iniziare.dart';
import 'package:gestione_fondi/schermate/movimenti.dart' show testoInAttesa;
import 'package:gestione_fondi/schermate/coppia.dart';
import 'package:gestione_fondi/schermate/giacenze.dart';
import 'package:gestione_fondi/schermate/salute.dart';
import 'package:gestione_fondi/schermate/resoconto_coppia.dart';
import 'package:gestione_fondi/schermate/detraibili.dart';
import 'package:gestione_fondi/schermate/abbonamenti.dart';
import 'package:gestione_fondi/schermate/anno_in_breve.dart';
import 'package:gestione_fondi/schermate/accesso.dart';
import 'package:gestione_fondi/schermate/aggiornamento.dart';
import 'package:gestione_fondi/schermate/analisi.dart';
import 'package:gestione_fondi/schermate/conto_deposito.dart';
import 'package:gestione_fondi/schermate/contanti.dart';
import 'package:gestione_fondi/schermate/mutuo.dart';
import 'package:gestione_fondi/schermate/esporta.dart';
import 'package:gestione_fondi/schermate/flusso.dart';
import 'package:gestione_fondi/schermate/importa_estratto.dart';
import 'package:gestione_fondi/schermate/investimenti.dart';
import 'package:gestione_fondi/schermate/letture.dart';
import 'package:gestione_fondi/schermate/registro.dart';
import 'package:gestione_fondi/schermate/previsione.dart';
import 'package:gestione_fondi/schermate/scadenze.dart';
import 'package:gestione_fondi/schermate/spendibile.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart' hide Column;
import 'package:supabase_flutter/supabase_flutter.dart' show AuthClientOptions, SupabaseClient;

import 'aiuti/ponte_finto.dart';

import 'package:gestione_fondi/comune/errori.dart' show testoOffline;
import 'package:gestione_fondi/schermate/cancello.dart' show motivoSessioneScaduta;

class CanaleFinto implements CanaleNotifiche {
  final mostrate = <String>[];

  @override
  bool get programmabile => false;

  @override
  Future<void> inizializza() async {}

  @override
  Future<bool> chiediPermesso() async => true;

  @override
  Future<void> mostra(int id, String titolo, String testo, {bool avviso = false}) async =>
      mostrate.add(titolo);

  @override
  Future<void> programma(List<Promemoria> promemoria) async {}
}

/// Fonte delle versioni che risponde sempre con lo stesso numero.
class FonteVersioneFissa implements FonteVersioni {
  FonteVersioneFissa(this.numero, {this.conFile = false});
  final int numero;

  /// Con il link diretto al file da scaricare (installer o APK).
  final bool conFile;

  @override
  Future<VersioneDisponibile?> ultima() async => VersioneDisponibile(
    numero,
    Uri.parse('https://github.com/esempio/releases/tag/build-$numero'),
    scarica: conFile
        ? Uri.parse('https://github.com/esempio/releases/download/build-$numero/GestioneFondi-Setup.exe')
        : null,
  );
}

/// Lettore di scontrini che restituisce sempre la stessa foto.
class LettoreFinto implements LettoreScontrini {
  LettoreFinto(this.foto);
  final FotoScontrino foto;
  bool? galleria;

  @override
  Future<FotoScontrino?> scatta({bool galleria = false}) async {
    this.galleria = galleria;
    return foto;
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('it_IT'));

  late Directory cartella;
  late PowerSyncDatabase db;

  setUp(() async {
    cartella = await Directory.systemTemp.createTemp('widget_test');
    db = PowerSyncDatabase(schema: schema, path: '${cartella.path}/prova.db');
    await db.initialize();
  });

  // Il database non viene chiuso: le letture aperte durante il tempo finto dei
  // widget test lo terrebbero in attesa. La cartella temporanea viene rimossa.
  tearDown(() => cartella.delete(recursive: true));

  /// Lascia lavorare il database (che gira fuori dal tempo finto dei test) e ridisegna.
  Future<void> attendi(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Legge dal database facendo intanto girare lo schermo: una lettura diretta con
  /// runAsync può restare in coda dietro alle letture della UI, ferme nel tempo finto.
  Future<T> leggi<T>(WidgetTester tester, Future<T> Function() lettura) async {
    var fatta = false;
    final futuro = lettura();
    futuro.whenComplete(() => fatta = true).ignore();
    for (var i = 0; i < 20 && !fatta; i++) {
      await attendi(tester);
    }
    return futuro;
  }

  /// Aspetta che compaia [f] (il database lavora fuori dal tempo finto).
  Future<void> aspetta(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 10 && f.evaluate().isEmpty; i++) {
      await attendi(tester);
    }
  }

  /// Come [aspetta], ma finche' [f] non sparisce.
  Future<void> aspettaCheSparisca(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 6 && f.evaluate().isNotEmpty; i++) {
      await attendi(tester);
    }
  }

  /// Smonta le schermate, cosi' le letture in ascolto sul database si chiudono.
  Future<void> chiudi(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await attendi(tester);
  }

  Widget app({
    GestorePromemoria Function(Archivio)? promemoria,
    ArchivioScontrini? scontrini,
    ArchivioSegnalazioni? segnalazioni,
    GestoreBlocco? blocco,
    ControlloAggiornamenti? aggiornamenti,
    LettoreScontrini? lettore,
    Widget home = const Guscio(),
    String server = 'http://localhost:54321',
  }) {
    // client che non viene mai usato per la rete in questi test
    final client = SupabaseClient(
      server,
      'chiave-di-prova',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
    return Servizi(
      archivio: archivio,
      sinc: Sincronizzazione(db, client),
      promemoria: promemoria?.call(archivio),
      scontrini: scontrini,
      segnalazioni: segnalazioni,
      blocco: blocco,
      aggiornamenti: aggiornamenti,
      lettore: lettore,
      child: GestioneFondiApp(home: home),
    );
  }

  testWidgets('la struttura mostra le cinque sezioni', timeout: const Timeout(Duration(seconds: 60)), (
    tester,
  ) async {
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
        () => db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          ['99999999-0000-0000-0000-000000000001', utente],
        ),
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

  testWidgets('benvenuto: in coppia crea lo spazio, il conto in comune e i contanti, una volta sola', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const utente = '11111111-1111-1111-1111-111111111111';
    final archivio = Archivio(db, utenteId: () => utente);
    await tester.runAsync(
      () => db.execute(
        "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
        ['99999999-0000-0000-0000-000000000001', utente],
      ),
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
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          [personale, utente],
        );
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
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          [personale, utente],
        );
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
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          [personale, utente],
        );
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
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          [personale, utente],
        );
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
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          [personale, utente],
        );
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
      await tester.enterText(
        find.widgetWithText(TextField, 'Reddito netto al mese di Anna Bianchi (€)'),
        '1400',
      );
      await tester.pump();
      expect(find.text('Tu 60% · Anna Bianchi 40%'), findsOneWidget);
      await tester.tap(find.text('Usa queste quote'));
      await attendi(tester);
      final quote = await leggi(
        tester,
        () => db.getAll('SELECT quota_default FROM space_members ORDER BY id'),
      );
      expect(quote.map((r) => r['quota_default']), [60, 40]);

      String? copiato;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copiato = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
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

  testWidgets('striscia di stato: offline con modifiche in attesa, modifica rifiutata, Avanzate', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const utente = '11111111-1111-1111-1111-111111111111';
    const personale = '99999999-0000-0000-0000-000000000001';
    final archivio = Archivio(db, utenteId: () => utente);
    await tester.runAsync(() async {
      await db.execute(
        "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
        [personale, utente],
      );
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
      await db.execute(
        "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
        [personale, utente],
      );
      await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    });
    await tester.pumpWidget(app());
    await attendi(tester);
    tester.widget<NavigationRail>(find.byType(NavigationRail)).onDestinationSelected!(4);
    await attendi(tester);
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
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('mario@example.com')),
      findsOneWidget,
    );
    expect(find.text('Codice dall\'email'), findsNothing);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Mandami il codice'), findsNothing);
    await chiudi(tester);
  });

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
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          [personale, utente],
        );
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
      final attiva = await leggi(
        tester,
        () => db.get("SELECT attiva FROM recurrences WHERE nome = 'Palestra'"),
      );
      expect(attiva['attiva'], 0);
      await chiudi(tester);
    },
  );

  testWidgets('movimenti: una voce in attesa dalla banca è già scalata e lo dice', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const utente = '11111111-1111-1111-1111-111111111111';
    const personale = '99999999-0000-0000-0000-000000000001';
    final archivio = Archivio(db, utenteId: () => utente);
    await tester.runAsync(() async {
      await db.execute(
        "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
        [personale, utente],
      );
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
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          [personale, utente],
        );
        await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
        await archivio.creaConto(spaceId: personale, nome: 'Contanti', tipo: 'contanti');
      });

      await tester.pumpWidget(app());
      await attendi(tester);
      await tester.tap(find.text('Movimenti').first);
      await aspetta(tester, find.text('Nuovo movimento'));
      await tester.tap(find.text('Nuovo movimento'));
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
        () => db.get(
          'SELECT t.importo_cent, a.nome FROM transactions t JOIN accounts a ON a.id = t.account_id',
        ),
      );
      expect((riga['importo_cent'], riga['nome']), (-1250, 'Contanti'));

      // selezione: segna il movimento come trasferimento interno
      tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seleziona'));
      await tester.pump();
      expect(find.text('1 selezionato'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Trasferimento'));
      await aspetta(tester, find.textContaining('segnati come trasferimento interno'));
      expect(find.text('1 movimenti segnati come trasferimento interno'), findsOneWidget);
      final tipo = await leggi(tester, () => db.get('SELECT tipo FROM transactions'));
      expect(tipo['tipo'], 'giroconto');
      await chiudi(tester);
    },
  );

  testWidgets(
    'nuova spesa: legge lo scontrino dalla foto e lo allega',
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
      final scontrini = ArchivioScontrini(db, cartella: Directory('${cartella.path}/scontrini'));
      final lettore = LettoreFinto(
        FotoScontrino(
          byte: Uint8List.fromList(List.filled(64, 7)),
          estensione: 'jpg',
          lettura: LetturaScontrino(
            totaleCent: 1028,
            data: DateTime(2026, 12, 6),
            negozio: 'Supermercato Esempio',
          ),
        ),
      );

      await tester.pumpWidget(app(scontrini: scontrini, lettore: lettore));
      await attendi(tester);
      await tester.tap(find.text('Movimenti').first);
      await aspetta(tester, find.text('Nuovo movimento'));
      await tester.tap(find.text('Nuovo movimento'));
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
    },
  );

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
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          [personale, utente],
        );
        final coppia = await archivio.creaSpazioCondiviso('Coppia');
        final comune = await archivio.creaConto(
          spaceId: coppia,
          nome: 'Revolut cointestato',
          tipo: 'corrente',
        );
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

      Finder segmento(String nome) =>
          find.descendant(of: find.byType(SegmentedButton<Sezione>), matching: find.text(nome));

      await tester.pumpWidget(app());
      await aspetta(tester, segmento('Tutto'));
      await aspetta(tester, find.text('Conti condivisi'));
      expect(segmento('Tutto'), findsOneWidget);
      expect(find.text('Conti condivisi'), findsOneWidget);
      expect(find.text('Conti personali'), findsOneWidget);

      await tester.tap(find.text('Movimenti').first);
      await aspetta(tester, find.text('Regalo personale'));
      expect(find.text('Spesa comune'), findsOneWidget);
      expect(find.text('Regalo personale'), findsOneWidget);

      await aspetta(tester, segmento('Personale'));
      await tester.tap(segmento('Personale'));
      await aspettaCheSparisca(tester, find.text('Spesa comune'));
      expect(find.text('Spesa comune'), findsNothing);
      expect(find.text('Regalo personale'), findsOneWidget);

      // la scelta vale anche nel cruscotto
      await tester.tap(find.text('Cruscotto').first);
      await aspetta(tester, find.text('Conti personali'));
      expect(find.text('Conti condivisi'), findsNothing);
      expect(find.text('Conti personali'), findsOneWidget);

      await tester.tap(segmento('Coppia'));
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
            await tx.execute(
              'INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, ?, ?, ?, ?)',
              [id, parent, livello, 'spesa', nome],
            );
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
      await aspetta(tester, find.textContaining('Da categorizzare ('));
      expect(find.textContaining('Da categorizzare ('), findsOneWidget);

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
      await attendi(tester);
      expect(find.text('Bar Centrale'), findsWidgets);
      expect(find.text('Pizzeria Esempio'), findsWidgets);
      expect(find.text('Google'), findsNothing);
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
            [
              idCategoria(chiave),
              parent == null ? null : idCategoria(parent),
              livello,
              'spesa',
              nome,
              chiave,
            ],
          );
        }
        final spazio = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(
          spaceId: spazio,
          nome: 'Revolut cointestato',
          tipo: 'corrente',
        );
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
      for (var i = 0; i < 30 && !pronta(); i++) {
        await attendi(tester);
      }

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

      await tester.pumpWidget(
        app(home: ImportaEstratto(caricaFile: () async => (nome: 'movimenti.csv', byte: byte))),
      );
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
        final conto = await archivio.creaConto(
          spaceId: spazio,
          nome: 'Revolut cointestato',
          tipo: 'corrente',
        );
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
    await tester.tap(find.text('Budget del mese'));
    // Il budget fa più letture in sequenza: serve qualche giro in più.
    for (var i = 0; i < 4; i++) {
      await attendi(tester);
    }
    expect(find.textContaining('Nessun limite ancora'), findsOneWidget);

    await tester.tap(find.text('Obiettivi di risparmio'));
    for (var i = 0; i < 3; i++) {
      await attendi(tester);
    }
    expect(find.textContaining('Nessun obiettivo ancora'), findsOneWidget);
    await tester.tap(find.text('Nuovo obiettivo'));
    await attendi(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Fondo emergenze');
    await tester.enterText(find.widgetWithText(TextField, 'Quanto vuoi mettere da parte (€)'), '1000');
    await tester.tap(find.text('Salva'));
    for (var i = 0; i < 3; i++) {
      await attendi(tester);
    }
    expect(find.text('Fondo emergenze'), findsOneWidget);
    expect(find.text('0,00 € di 1.000,00 € · 0%'), findsOneWidget);

    await tester.tap(find.text('Metti da parte'));
    await attendi(tester);
    await tester.enterText(find.byType(TextField), '250');
    await tester.tap(find.text('Versa'));
    for (var i = 0; i < 3; i++) {
      await attendi(tester);
    }
    expect(find.text('250,00 € di 1.000,00 € · 25%'), findsOneWidget);
    expect(find.text('Tu 250,00 €'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets(
    'piani: viaggio con budget, valuta e spesa in contanti',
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
      for (var i = 0; i < 4; i++) {
        await attendi(tester);
      }
      // ultima scheda di Pianifica: sugli schermi stretti va fatta scorrere
      await tester.ensureVisible(find.text('Viaggi ed eventi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Viaggi ed eventi'));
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
    },
  );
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
      for (var i = 0; i < 4; i++) {
        await attendi(tester);
      }
      await tester.ensureVisible(find.text('Da mettere da parte'));
      await attendi(tester);
      await tester.tap(find.text('Da mettere da parte'));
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

  testWidgets(
    'amici: aggiungi chi ti deve e segna la restituzione',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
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
      await tester.tap(find.byTooltip('Amici e rimborsi'));
      await aspetta(tester, find.textContaining('Nessun conto in sospeso'));

      await tester.tap(find.text('Aggiungi'));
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
    },
  );
  testWidgets(
    'analisi: flusso dei soldi e calendario delle spese',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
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
    },
  );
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
      await tester.tap(find.byTooltip('Garanzie'));
      await aspetta(tester, find.textContaining('Nessuna garanzia segnata'));

      await tester.tap(find.text('Aggiungi'));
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
        final conto = await archivio.creaConto(
          spaceId: spazio,
          nome: 'Revolut cointestato',
          tipo: 'corrente',
        );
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
      for (var i = 0; i < 8 && find.text('Punti di attenzione').evaluate().isEmpty; i++) {
        await attendi(tester);
      }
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
      for (var i = 0; i < 8 && find.text('Nascondi').evaluate().length == prima; i++) {
        await attendi(tester);
      }
      expect(find.text('Nascondi').evaluate().length, prima - 1);
      expect(find.text('Mostra il consiglio nascosto'), findsOneWidget);
      await chiudi(tester);
    },
  );
  testWidgets('profilo: eliminare l\'account chiede la parola ELIMINA e spiega cosa sparisce', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await attendi(tester);
    await tester.tap(find.text('Profilo').first);
    await attendi(tester);
    expect(find.text('Elimina account'), findsOneWidget);
    await tester.tap(find.text('Elimina account'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminare l\'account?'), findsOneWidget);
    expect(find.textContaining('Vengono cancellati per sempre dal server'), findsOneWidget);
    expect(
      find.textContaining('Lo spazio di coppia, se c\'è un\'altra persona, passa a lei'),
      findsOneWidget,
    );
    expect(find.textContaining('prima esporta un backup'), findsOneWidget);
    // il bottone rosso si accende solo con la parola giusta
    FilledButton bottone() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Elimina per sempre'));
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
      ..erroreElenco = const ErroreBanca(
        'La funzione "banca" non è ancora pubblicata su Supabase.',
        stato: 503,
      )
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
        await archivio.creaConto(
          spaceId: '99999999-0000-0000-0000-000000000001',
          nome: 'Conto mio',
          tipo: 'corrente',
        );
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
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Chiave privata (contenuto del file .pem)'),
        'ciao',
      );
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
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final scrittore = ScrittoreSegnalazioniFinto()..errore = const SocketException('rete assente');
    final segnalazioni = ArchivioSegnalazioni(db, scrittore: scrittore, versione: 94);
    await tester.pumpWidget(app(segnalazioni: segnalazioni));
    await attendi(tester);
    tester.widget<NavigationRail>(find.byType(NavigationRail)).onDestinationSelected!(4);
    await attendi(tester);
    await tester.scrollUntilVisible(
      find.text('Segnala un problema'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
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
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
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
    expect(aperti, [
      Uri.parse('https://github.com/esempio/releases/download/build-14/GestioneFondi-Setup.exe'),
    ]);
    expect(find.textContaining('Quando il download finisce'), findsOneWidget);
    await chiudi(tester);
  });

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
      for (var i = 0; i < 4 && find.text('Patrimonio netto').evaluate().isEmpty; i++) {
        await attendi(tester);
      }
      expect(find.text('Patrimonio netto'), findsOneWidget);
      expect(find.text('975,00 €'), findsWidgets);
      await tester.tap(find.text('Patrimonio netto'));
      for (var i = 0; i < 4 && find.text('Saldi dei conti').evaluate().isEmpty; i++) {
        await attendi(tester);
      }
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
      Future<void> finche(Finder f) async {
        for (var i = 0; i < 10 && f.evaluate().isEmpty; i++) {
          await attendi(tester);
        }
      }

      await finche(find.text('Anna Bianchi ti deve 200,00 €'));
      expect(find.text('Anna Bianchi ti deve 200,00 €'), findsOneWidget);
      expect(find.text('oppure Anna Bianchi versa 400,00 € sul conto comune'), findsOneWidget);
      expect(find.text('Entrate del conto comune da attribuire'), findsOneWidget);

      // i contanti li ha versati lei
      await tester.tap(find.widgetWithText(OutlinedButton, 'Anna Bianchi'));
      await finche(find.text('Siete in pari'));
      expect(find.text('Siete in pari'), findsOneWidget);
      expect(find.text('Entrate del conto comune da attribuire'), findsNothing);
      final attribuita = await leggi(
        tester,
        () => db.get("SELECT pagato_da FROM transactions WHERE id = 't3'"),
      );
      expect(attribuita['pagato_da'], lei);

      // una spesa di coppia pagata da me con il mio conto
      await tester.tap(find.text('Aggiungi'));
      await attendi(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Importo (€)'), '30');
      await tester.enterText(find.widgetWithText(TextField, 'Descrizione'), 'Cena');
      await tester.tap(find.text('Salva'));
      await finche(find.text('Anna Bianchi ti deve 15,00 €'));
      expect(find.text('Anna Bianchi ti deve 15,00 €'), findsOneWidget);
      expect(find.textContaining('Spesa di coppia pagata col proprio conto'), findsOneWidget);

      // lei mi da' i 15 euro
      await tester.tap(find.text('Anna Bianchi ha pagato 15,00 €'));
      await attendi(tester);
      await tester.tap(find.text('Segna'));
      await finche(find.text('Siete in pari'));
      expect(find.text('Siete in pari'), findsOneWidget);
      expect(find.textContaining('Pareggio dato'), findsOneWidget);
      await chiudi(tester);
    },
  );

  testWidgets(
    'movimenti: segna e togli un trasferimento interno',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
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
    },
  );

  testWidgets(
    'movimenti: etichetta, scontrino e ricerca avanzata',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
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
      Navigator.of(tester.element(find.text('Etichette'))).pop();
      await attendi(tester);
      await aspetta(tester, find.textContaining('#Vacanza Sicilia'));
      expect(find.textContaining('#Vacanza Sicilia'), findsOneWidget);

      // ricerca avanzata per etichetta
      await tester.tap(find.text('Filtri'));
      await attendi(tester);
      expect(find.text('Ricerca avanzata'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Vacanza Sicilia'));
      await attendi(tester);
      await tester.tap(find.text('Mostra 1 movimento'));
      await attendi(tester);
      expect(find.text('Filtri (1)'), findsOneWidget);
      expect(find.text('1 movimento · uscite 18,50 €'), findsOneWidget);
      expect(find.text('Bar Centrale'), findsNothing);

      // tolto il filtro, poi solo i movimenti con scontrino
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(InputChip, '# Vacanza Sicilia'),
          matching: find.byIcon(Icons.clear),
        ),
      );
      await attendi(tester);
      expect(find.text('Bar Centrale'), findsWidgets);
      await tester.tap(find.text('Filtri'));
      await attendi(tester);
      await tester.tap(find.text('Solo con scontrino'));
      await attendi(tester);
      await tester.enterText(find.byKey(const Key('importo_minimo')), '4');
      await attendi(tester);
      await tester.tap(find.text('Mostra 1 movimento'));
      await attendi(tester);
      expect(find.text('Filtri (2)'), findsOneWidget);
      expect(find.text('Pizzeria Esempio'), findsNothing);

      // ricerca salvata e ripresa con un tocco
      await tester.tap(find.text('Salva ricerca'));
      await attendi(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Con scontrino');
      await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
      await aspetta(tester, find.widgetWithText(ActionChip, 'Con scontrino'));
      for (var i = 0; i < 2; i++) {
        await tester.tap(
          find.descendant(of: find.byType(InputChip), matching: find.byIcon(Icons.clear)).first,
        );
        await attendi(tester);
      }
      expect(find.text('Filtri'), findsOneWidget);
      expect(find.text('Pizzeria Esempio'), findsWidgets);
      await tester.tap(find.widgetWithText(ActionChip, 'Con scontrino'));
      await attendi(tester);
      expect(find.text('Filtri (2)'), findsOneWidget);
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
    },
  );

  testWidgets(
    'backup: crea il file e lo ripristina senza doppioni',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      await tester.runAsync(() async {
        final spazio = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(
          spaceId: spazio,
          nome: 'Revolut cointestato',
          tipo: 'corrente',
        );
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
      await tester.tap(find.text('Piano di risparmio'));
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
      expect(
        await tester.runAsync(() => archivio.pianoRisparmio.intensita()),
        IntensitaRisparmio.equilibrato,
      );

      // nel cruscotto, con l'intensità scelta
      await tester.tap(find.text('Cruscotto').first);
      await aspetta(tester, find.textContaining('Piano di risparmio: 480,00 €'));
      expect(find.text('Piano di risparmio: 480,00 € da mettere da parte'), findsOneWidget);
      expect(find.textContaining('Fatti 200,00 € · mancano 280,00 €'), findsOneWidget);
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
        return (
          c['conto_padre_id'] as String?,
          await archivio.interessiDeposito.impostazioni(c['id'] as String),
        );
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
      await aspetta(tester, find.text('Messi da parte · 10.000,00 €'));
      expect(find.text('Messi da parte · 10.000,00 €'), findsOneWidget);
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
        await archivio.interessiDeposito.salva(
          deposito,
          const ImpostazioniInteressi(piano: PianoRevolut.metal),
        );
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
        find.text(
          '${nomeMese(adesso.month)[0].toUpperCase()}${nomeMese(adesso.month).substring(1)} ${adesso.year}',
        ),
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

      await tester.tap(find.byTooltip('Modifica conto'));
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
        await archivio.interessiDeposito.salva(
          deposito,
          const ImpostazioniInteressi(piano: PianoRevolut.metal),
        );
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
        await tester.tap(find.byTooltip('Aggiorna saldo'));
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
      await tester.tap(find.text('Piano di risparmio'));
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
      expect(
        find.textContaining('IRPEF al 23% fino a 28.000 €, 33% fino a 50.000 €, 43% oltre'),
        findsOneWidget,
      );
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

  testWidgets(
    'blocco con l\'impronta: proposta dopo il PIN, messaggio se troppi tentativi',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var adesso = DateTime(2026, 12, 9, 10);
      final impronta = _ImprontaFinta();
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

  test('etichette dell\'asse: compatte, in euro interi o con i centesimi quando si ripetono', () {
    expect(etichetteAsse([0, 500000, 1000000, 1500000]), ['0 €', '5k €', '10k €', '15k €']);
    expect(etichetteAsse([1000000, 1005000, 1010000]), ['10.000 €', '10.050 €', '10.100 €']);
    // interessi di pochi centesimi al mese: con gli euro interi sarebbe sempre "0 €"
    expect(etichetteAsse([0, 20, 40, 60]), ['0,00 €', '0,20 €', '0,40 €', '0,60 €']);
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

  testWidgets(
    'acquisti a rate: proposta in Scadenze, salvata dal dialogo e riquadro con le rate che restano',
    (tester) async {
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
    },
  );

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
        await db.execute(
          "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
          [personale, utente],
        );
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
            [
              idCategoria(chiave),
              parent == null ? null : idCategoria(parent),
              livello,
              'spesa',
              nome,
              chiave,
            ],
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
      await tester.tap(find.text('Budget del mese'));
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
      await db.execute(
        "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
        [personale, utente],
      );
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
    final r = await leggi(
      tester,
      () => db.get("SELECT importo_cent FROM recurrences WHERE nome = 'Spotify'"),
    );
    expect(r['importo_cent'], -1299);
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
      await archivio.interessiDeposito.salva(
        deposito,
        const ImpostazioniInteressi(piano: PianoRevolut.metal),
      );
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

  testWidgets('mutuo: piano alla francese, prossima rata, estinzione anticipata e simulatore', (
    tester,
  ) async {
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
    await tester.tap(find.byTooltip('Piano del prestito'));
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
              onPressed: () async =>
                  rataScelta = await apriSimulatoreMutuo(context, entrateMensiliCent: 200000),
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
    expect(
      find.textContaining('delle tue entrate di un mese normale (2.000,00 €): eccessiva'),
      findsOneWidget,
    );
    expect(find.textContaining('potresti chiedere fino a'), findsOneWidget);
    await tester.tap(find.text('Usa questa rata'));
    await tester.pumpAndSettle();
    expect(rataScelta, rata);
    expect(tester.takeException(), isNull);
    await chiudi(tester);
  });

  testWidgets('investimenti: conto titoli con posizioni, imposte stimate, vendita e conto allineato', (
    tester,
  ) async {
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
    await tester.tap(find.byTooltip('Aggiungi posizione'));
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
    await tester.tap(find.byTooltip('Ho contato i contanti'));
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

  testWidgets('nuova spesa in valuta: convertita in euro al cambio BCE, con l\'originale nelle note', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const utente = '11111111-1111-1111-1111-111111111111';
    const personale = '99999999-0000-0000-0000-000000000001';
    final archivio = Archivio(db, utenteId: () => utente);
    final adesso = DateTime.now();
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    await tester.runAsync(() async {
      await db.execute(
        "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
        [personale, utente],
      );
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
    await aspetta(tester, find.text('Nuovo movimento'));
    await tester.tap(find.text('Nuovo movimento'));
    await aspetta(tester, find.text('Importo'));
    await tester.tap(find.text('Pagato in un\'altra valuta?'));
    // i cambi salvati arrivano subito: dollari proposti, sterline nell'elenco
    await aspetta(tester, find.text('USD · Dollaro statunitense'));
    await aspetta(tester, find.textContaining('1 € = 1,25 USD (BCE'));
    await tester.enterText(find.widgetWithText(TextField, 'Importo'), '125');
    await tester.pump();
    expect(
      find.textContaining('= 100,00 € · 1 € = 1,25 USD (BCE ${oggi.day}/${oggi.month})'),
      findsOneWidget,
    );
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
    await tester.ensureVisible(find.text('Nuovo movimento').last);
    await tester.tap(find.text('Nuovo movimento').last);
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

class _ImprontaFinta implements Biometria {
  var esito = EsitoBiometria.riuscita;
  var chiamate = 0;

  @override
  String get nome => 'l\'impronta';

  @override
  Future<bool> disponibile() async => true;

  @override
  Future<EsitoBiometria> verifica(String motivo) async {
    chiamate++;
    return esito;
  }
}

/// Tabella "segnalazioni" finta per i test dei widget.
class ScrittoreSegnalazioniFinto implements ScrittoreSegnalazioni {
  final righe = <Map<String, dynamic>>[];
  Object? errore;

  @override
  Future<void> inserisci(Map<String, dynamic> riga) async {
    if (errore != null) throw errore!;
    righe.add(riga);
  }
}
