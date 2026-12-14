import 'aiuti/tutto_schermo.dart';

void main() {
  preparaBanco();

  testWidgets(
    'dividere un movimento: la somma deve tornare, ogni riga vuole la categoria, poi salva',
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final cibo = idCategoria('spesa.alimentari.supermercato.supermercato');
      final casa = idCategoria('spesa.shopping.acquisti.casa');
      final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
      await tester.runAsync(() async {
        await db.writeTransaction((tx) async {
          for (final (id, parent, livello, nome) in [
            ('a1', null, 1, 'Alimentari'),
            ('a1c', 'a1', 2, 'Supermercato'),
            (cibo, 'a1c', 3, 'Spesa al supermercato'),
            ('s1', null, 1, 'Shopping'),
            ('s1c', 's1', 2, 'Acquisti'),
            (casa, 's1c', 3, 'Cose per la casa'),
          ]) {
            await tx.execute(
              'INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, ?, ?, ?, ?)',
              [id, parent, livello, 'spesa', nome],
            );
          }
        });
        final spazio = await archivio.creaSpazioCondiviso('Coppia');
        final conto = await archivio.creaConto(spaceId: spazio, nome: 'Cointestato', tipo: 'corrente');
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 8000,
          data: DateTime.now(),
          descrizione: 'Esselunga',
        );
      });

      await tester.pumpWidget(app());
      await attendi(tester);
      await tester.tap(find.text('Movimenti').first);
      await aspetta(tester, find.text('Esselunga'));
      await tester.tap(find.text('Esselunga').first);
      await aspetta(tester, find.text('Dividi su più categorie'));
      await tester.tap(find.text('Dividi su più categorie'));
      await aspetta(tester, find.text('Tutto assegnato'));

      // all'apertura: una riga con tutto il totale e una vuota
      expect(find.text('Tutto assegnato'), findsOneWidget);
      expect(find.text('Scegli la categoria'), findsNWidgets(2));

      // 60 € di spesa e 15 € per la casa: mancano 5 €
      await tester.enterText(find.byKey(const ValueKey('riga-0')), '60');
      await tester.enterText(find.byKey(const ValueKey('riga-1')), '15');
      await tester.pump();
      expect(find.textContaining('Da assegnare: 5,00'), findsOneWidget);

      // senza categoria non salva
      await tester.tap(find.text('Salva'));
      await tester.pump();
      expect(find.text('Scegli la categoria di ogni riga con un importo'), findsOneWidget);

      Future<void> scegli(int riga, String cerca, String nome) async {
        await tester.tap(find.text('Scegli la categoria').at(riga));
        await attendi(tester);
        await tester.enterText(find.byType(SearchBar).last, cerca);
        await attendi(tester);
        await tester.tap(find.text(nome).last);
        await attendi(tester);
      }

      await scegli(0, 'supermercato', 'Spesa al supermercato');
      // la prima riga ora ha il nome: "Scegli la categoria" resta solo sulla seconda
      await scegli(0, 'casa', 'Cose per la casa');

      // la somma non torna: messaggio con quanto manca, nulla salvato
      await tester.tap(find.text('Salva'));
      await tester.pump();
      expect(find.text('Mancano 5,00 € per arrivare al totale'), findsOneWidget);
      expect(await leggi(tester, () => archivio.movimenti().first.then((e) => e.single.numeroSplit)), 1);

      // troppo: lo dice in rosso
      await tester.enterText(find.byKey(const ValueKey('riga-1')), '25');
      await tester.pump();
      expect(find.textContaining('Hai assegnato 5,00'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('riga-1')), '20');
      await tester.pump();
      expect(find.text('Tutto assegnato'), findsOneWidget);
      await tester.tap(find.text('Salva'));
      await aspetta(tester, find.text('Movimento diviso su più categorie'));
      expect(find.text('Movimento diviso su più categorie'), findsWidgets);

      final m = await leggi(tester, () => archivio.movimenti().first.then((e) => e.single));
      final righe = await leggi(tester, () => archivio.righeDi(m.id));
      expect({for (final r in righe) r.categoryId: r.importoCent}, {cibo: -6000, casa: -2000});
      await chiudi(tester);
    },
  );
}
