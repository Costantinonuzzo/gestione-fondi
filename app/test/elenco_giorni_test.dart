import 'package:flutter_test/flutter_test.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:gestione_fondi/schermate/elenco_giorni.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

/// Movimenti inventati: [perGiorno] spese da 10 € in ognuno degli ultimi [giorni] giorni.
List<VoceMovimento> _movimenti({int giorni = 20, int perGiorno = 3}) {
  final oggi = DateUtils.dateOnly(DateTime.now());
  return [
    for (var g = 0; g < giorni; g++)
      for (var k = 0; k < perGiorno; k++)
        VoceMovimento(
          id: 'm$g-$k',
          data: oggi.subtract(Duration(days: g)),
          descrizione: 'Spesa $g-$k',
          importoCent: -1000,
          tipo: 'uscita',
          conto: 'Conto di prova',
          categorie: '',
        ),
  ];
}

Widget _elenco(List<VoceMovimento> voci) => MaterialApp(
  home: Scaffold(
    body: ElencoAGiorni(
      sopra: const [SizedBox(height: 40, child: Text('Sopra'))],
      voci: voci,
      riga: (m) => SizedBox(height: 56, child: Text(m.descrizione)),
    ),
  ),
);

void main() {
  setUpAll(() => initializeDateFormatting('it_IT'));

  testWidgets('movimenti a giorni: titoletto con il totale, fermo in alto scorrendo', (tester) async {
    await tester.pumpWidget(_elenco(_movimenti()));
    await tester.pump();
    // oggi e ieri per nome, con il totale del giorno (tre spese da 10 €)
    expect(find.text('Oggi'), findsOneWidget);
    expect(find.text('Ieri'), findsOneWidget);
    expect(find.text('-30,00 €'), findsWidgets);
    // in cima non c'e' ancora un giorno: niente titoletto fermo
    final sopraLElenco = find.descendant(of: find.byType(ElencoAGiorni), matching: find.byType(Positioned));
    expect(sopraLElenco, findsNothing);

    // scorrendo dentro il quinto giorno, il suo titoletto resta in alto
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pump();
    await tester.pump();
    final fermo = find.descendant(of: sopraLElenco, matching: find.byType(Text));
    expect(fermo, findsWidgets);
    final cima = tester.getTopLeft(find.byType(ListView)).dy;
    expect(tester.getTopLeft(fermo.first).dy, lessThan(cima + 20));
    // e' il giorno della prima riga che si vede in alto
    final righeInCima = find.byWidgetPredicate(
      (w) => w is Text && (w.data ?? '').startsWith('Spesa ') && tester.getTopLeft(find.byWidget(w)).dy < cima + 56,
    );
    final giorno = int.parse(tester.widget<Text>(righeInCima.first).data!.split(' ')[1].split('-')[0]);
    final atteso = DateUtils.dateOnly(DateTime.now()).subtract(Duration(days: giorno));
    final scritto = tester.widget<Text>(fermo.first).data!;
    expect(scritto.toLowerCase(), contains('${atteso.day} '));
  });

  testWidgets('movimenti a giorni: con un movimento solo il totale non si ripete', (tester) async {
    await tester.pumpWidget(_elenco(_movimenti(giorni: 3, perGiorno: 1)));
    await tester.pump();
    expect(find.text('Oggi'), findsOneWidget);
    expect(find.text('-10,00 €'), findsNothing);
  });
}
