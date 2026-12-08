import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:gestione_fondi/dati/schema.dart';
import 'package:gestione_fondi/dati/servizi.dart';
import 'package:gestione_fondi/dati/sincronizzazione.dart';
import 'package:gestione_fondi/guscio.dart';
import 'package:gestione_fondi/main.dart';
import 'package:gestione_fondi/schermate/importa_revolut.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart' hide Column;
import 'package:supabase_flutter/supabase_flutter.dart' show AuthClientOptions, SupabaseClient;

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
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Smonta le schermate, cosi' le letture in ascolto sul database si chiudono.
  Future<void> chiudi(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await attendi(tester);
  }

  Widget app() {
    // client che non viene mai usato per la rete in questi test
    final client = SupabaseClient('http://localhost:54321', 'chiave-di-prova',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    return Servizi(
      archivio: Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111'),
      sinc: Sincronizzazione(db, client),
      child: const GestioneFondiApp(home: Guscio()),
    );
  }

  testWidgets('la struttura mostra le cinque sezioni', timeout: const Timeout(Duration(seconds: 60)), (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await attendi(tester);
    for (final s in ['Cruscotto', 'Movimenti', 'Scadenze', 'Importa', 'Profilo']) {
      expect(find.text(s), findsWidgets);
    }
    await tester.tap(find.text('Scadenze').first);
    await attendi(tester);
    expect(find.textContaining('bollette'), findsOneWidget);
    await chiudi(tester);
  });

  testWidgets('primo avvio: crea lo spazio di coppia e il conto cointestato',
      timeout: const Timeout(Duration(seconds: 60)), (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await attendi(tester);
    expect(find.text('Crea spazio di coppia'), findsOneWidget);

    await tester.tap(find.text('Crea spazio di coppia'));
    await attendi(tester);

    expect(find.text('Crea spazio di coppia'), findsNothing);
    expect(find.text('Revolut cointestato'), findsWidgets);
    expect(find.text('Conti condivisi'), findsOneWidget);
    final spazi = await tester.runAsync(() => db.getAll('SELECT nome, tipo FROM spaces'));
    expect(spazi!.single['tipo'], 'condiviso');
    await chiudi(tester);
  });

  testWidgets('anteprima import Revolut con cointestato riconosciuto', (tester) async {
    final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('it', 'IT'),
      supportedLocales: const [Locale('it', 'IT')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: ImportaRevolut(caricaFile: () async => (nome: 'estratto.csv', testo: csv)),
    ));
    await tester.tap(find.text('Scegli file CSV'));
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
}
