// Cruscotto su misura: moduli da mostrare e ordinare, strumenti preferiti,
// foglio "Aggiungi" dal + e categorie piu' usate nel nuovo movimento.
import 'package:gestione_fondi/comune/moduli.dart' show GrigliaScorciatoie;
import 'package:gestione_fondi/dati/cruscotto.dart';
import 'package:gestione_fondi/schermate/strumenti.dart' show PaginaStrumenti;

import 'aiuti/tutto_schermo.dart';

const _utente = '11111111-1111-1111-1111-111111111111';
const _personale = '99999999-0000-0000-0000-000000000001';

/// Spazio personale (come lo crea il server) con un conto e i contanti.
Future<Archivio> _conConti(WidgetTester tester) async {
  final archivio = Archivio(db, utenteId: () => _utente);
  await tester.runAsync(() async {
    await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
      _personale,
      _utente,
    ]);
    await archivio.creaConto(spaceId: _personale, nome: 'Conto di prova', tipo: 'corrente');
    await archivio.creaConto(spaceId: _personale, nome: 'Contanti', tipo: 'contanti');
  });
  return archivio;
}

/// Lascia finire l'entrata o l'uscita di una pagina, un fotogramma alla volta
/// (un salto unico chiude l'animazione ma la pagina sparisce solo dopo).
Future<void> _transizione(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _nellaGriglia(String nome) =>
    find.descendant(of: find.byType(GrigliaScorciatoie), matching: find.text(nome));

void main() {
  preparaBanco();

  test('disposizione del cruscotto: testo salvato, moduli nuovi e voci sconosciute', () {
    final predefinita = DisposizioneCruscotto.predefinita;
    expect(predefinita.ordine, ModuloCruscotto.values);
    expect(predefinita.nascosti, {ModuloCruscotto.budget, ModuloCruscotto.obiettivi});
    expect(DisposizioneCruscotto.daTesto(null).testo, predefinita.testo);
    expect(DisposizioneCruscotto.daTesto(predefinita.testo).testo, predefinita.testo);

    // una versione vecchia senza "scadenze" e con un modulo che non esiste piu'
    final letta = DisposizioneCruscotto.daTesto('conti,-strumenti,saldo,sparito,mese');
    // i moduli che mancano entrano subito dopo quello che li precede nell'ordine di partenza
    expect(letta.ordine.take(4), [
      ModuloCruscotto.conti,
      ModuloCruscotto.strumenti,
      ModuloCruscotto.evidenza,
      ModuloCruscotto.scadenze,
    ]);
    expect(letta.nascosti, containsAll([ModuloCruscotto.strumenti, ModuloCruscotto.budget]));
    expect(letta.nascosti, isNot(contains(ModuloCruscotto.scadenze)));
    expect(letta.ordine.toSet(), ModuloCruscotto.values.toSet());
    expect(letta.ordine.length, ModuloCruscotto.values.length);

    final spostata = predefinita.sposta(0, 3).mostra(ModuloCruscotto.budget, true);
    expect(spostata.ordine[3], ModuloCruscotto.saldo);
    expect(spostata.visibili, contains(ModuloCruscotto.budget));
    expect(DisposizioneCruscotto.daTesto(spostata.testo).testo, spostata.testo);
    expect(spostata.predefinitaUguale, isFalse);
  });

  testWidgets('strumenti preferiti: quattro nel cruscotto, gli altri in Tutti gli strumenti', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = await _conConti(tester);

    await tester.pumpWidget(app());
    await aspetta(tester, _nellaGriglia('Tutti gli strumenti'));
    // senza spazio di coppia, al posto di "Coppia" ci sono i consigli
    for (final nome in ['Patrimonio', 'Salute', 'Consigli', 'E se…']) {
      expect(_nellaGriglia(nome), findsOneWidget, reason: nome);
    }
    expect(_nellaGriglia('Spese 730'), findsNothing);

    await tester.tap(_nellaGriglia('Tutti gli strumenti'));
    await aspetta(tester, find.text('Simulazioni'));
    await _transizione(tester);
    expect(find.text('Tasse e documenti'), findsOneWidget);
    expect(find.descendant(of: find.byType(PaginaStrumenti), matching: find.text('Coppia')), findsNothing);
    expect(find.textContaining('ora 4 di 4'), findsOneWidget);

    // pieni: una quinta stella non entra
    await tester.tap(find.byTooltip('Metti Spese 730 tra i preferiti'));
    await tester.pump();
    expect(find.textContaining('ci stanno 4 preferiti'), findsOneWidget);

    await tester.tap(find.byTooltip('Togli Salute dai preferiti'));
    await aspetta(tester, find.textContaining('ora 3 di 4'));
    await tester.tap(find.byTooltip('Metti Spese 730 tra i preferiti'));
    await aspetta(tester, find.byTooltip('Togli Spese 730 dai preferiti'));
    final salvati = await leggi(tester, () => archivio.cruscotto.preferiti().first);
    expect(salvati, ['patrimonio', 'consigli', 'simulatore', 'detraibili']);

    Navigator.of(tester.element(find.text('Tutti gli strumenti').last)).pop();
    await aspetta(tester, _nellaGriglia('Spese 730'));
    expect(_nellaGriglia('Salute'), findsNothing);
    await chiudi(tester);
  });

  testWidgets('personalizza il cruscotto: nascondi, mostra e ripristina i moduli', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = await _conConti(tester);

    await tester.pumpWidget(app());
    await aspetta(tester, find.byType(GrigliaScorciatoie));
    expect(find.text('Obiettivi di risparmio'), findsNothing);

    await dalMenu(tester, 'Personalizza il cruscotto');
    await aspetta(tester, find.text('Ripristina'));
    await _transizione(tester);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Strumenti'));
    await attendi(tester);
    await tester.ensureVisible(find.widgetWithText(SwitchListTile, 'Obiettivi di risparmio'));
    await tester.tap(find.widgetWithText(SwitchListTile, 'Obiettivi di risparmio'));
    await attendi(tester);
    final salvata = await leggi(tester, () => archivio.cruscotto.disposizione().first);
    expect(salvata.visibili, contains(ModuloCruscotto.obiettivi));
    expect(salvata.nascosti, contains(ModuloCruscotto.strumenti));

    Navigator.of(tester.element(find.text('Ripristina'))).pop();
    await _transizione(tester);
    await aspetta(tester, find.text('Nessun obiettivo ancora'));
    expect(find.byType(GrigliaScorciatoie), findsNothing);

    // il bottone in fondo al cruscotto porta alla stessa pagina
    await tester.ensureVisible(find.widgetWithText(TextButton, 'Personalizza il cruscotto'));
    await tester.tap(find.widgetWithText(TextButton, 'Personalizza il cruscotto'));
    await aspetta(tester, find.text('Ripristina'));
    await _transizione(tester);
    await tester.tap(find.text('Ripristina'));
    await aspetta(tester, find.textContaining('come all\'inizio'));
    Navigator.of(tester.element(find.text('Ripristina'))).pop();
    await _transizione(tester);
    await aspetta(tester, find.byType(GrigliaScorciatoie));
    expect(find.text('Nessun obiettivo ancora'), findsNothing);
    expect(await leggi(tester, () => db.getAll("SELECT id FROM impostazioni WHERE id LIKE 'cruscotto.%'")), isEmpty);
    await chiudi(tester);
  });

  testWidgets('il + apre il foglio Aggiungi; il nuovo movimento propone le categorie più usate', (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final archivio = await _conConti(tester);
    final musica = idCategoria('spesa.abbonamenti_digitali.streaming.musica');
    await tester.runAsync(() async {
      await db.writeTransaction((tx) async {
        for (final (id, parent, livello, tipo, nome) in [
          ('m2', null, 1, 'spesa', 'Abbonamenti digitali'),
          ('m2c', 'm2', 2, 'spesa', 'Streaming'),
          (musica, 'm2c', 3, 'spesa', 'Musica'),
        ]) {
          await tx.execute('INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, ?, ?, ?, ?)', [
            id,
            parent,
            livello,
            tipo,
            nome,
          ]);
        }
      });
      final conto = (await archivio.conti().first).firstWhere((c) => c.tipo == 'corrente').id;
      for (var i = 0; i < 2; i++) {
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 999,
          data: DateTime.now().subtract(Duration(days: i + 1)),
          descrizione: 'Abbonamento',
          categoryId: musica,
        );
      }
    });

    await tester.pumpWidget(app());
    await aspetta(tester, find.byTooltip('Aggiungi'));
    await tester.tap(find.byTooltip('Aggiungi'));
    await aspetta(tester, find.text('Scadenza'));
    for (final voce in ['Spesa', 'Entrata', 'Trasferimento', 'Scadenza']) {
      expect(find.descendant(of: find.byType(BottomSheet), matching: find.text(voce)), findsOneWidget);
    }
    // senza fotocamera niente scontrino
    expect(find.text('Scontrino'), findsNothing);
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Spesa')));
    await aspetta(tester, find.widgetWithText(ChoiceChip, 'Musica'));
    expect(find.text('Trasferimento'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Altre categorie'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Importo'), '9,99');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Musica'));
    await tester.pump();
    expect(find.text('Abbonamenti digitali › Streaming › Musica'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
    await aspetta(tester, find.textContaining('salvata'));
    final righe = await leggi(
      tester,
      () => db.getAll('SELECT s.category_id FROM transaction_splits s JOIN transactions t ON t.id = s.transaction_id'),
    );
    expect(righe.where((r) => r['category_id'] == musica).length, 3);

    // l'entrata parte dal suo tipo, senza le categorie delle spese
    tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).removeCurrentSnackBar();
    await _transizione(tester);
    await aggiungi(tester, 'Entrata');
    await aspetta(tester, find.text('Importo'));
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Entrata')).selected, isTrue);
    expect(find.widgetWithText(ChoiceChip, 'Musica'), findsNothing);
    expect(find.text('Scegli la categoria'), findsOneWidget);
    await chiudi(tester);
  });
}
