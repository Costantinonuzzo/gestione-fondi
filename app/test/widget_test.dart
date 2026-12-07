import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestione_fondi/main.dart';
import 'package:gestione_fondi/schermate/importa_revolut.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it_IT'));

  testWidgets('la struttura mostra le cinque sezioni', (tester) async {
    await tester.pumpWidget(const GestioneFondiApp());
    for (final s in ['Cruscotto', 'Movimenti', 'Scadenze', 'Obiettivi', 'Importa']) {
      expect(find.text(s), findsWidgets);
    }
    await tester.tap(find.text('Scadenze'));
    await tester.pumpAndSettle();
    expect(find.textContaining('bollette'), findsOneWidget);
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
