import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final affitto = ScadenzaPromemoria(
    id: 'affitto',
    nome: 'Affitto',
    importoCent: -90000,
    frequenza: Frequenza.mensile,
    inizio: DateTime(2026, 1, 5),
  );

  test('avvisi 7 e 1 giorno prima alle 9, in ordine', () {
    final p = pianificaPromemoria([affitto], dal: DateTime(2026, 12, 8, 10), al: DateTime(2027, 1, 31));
    expect(p.map((x) => x.quando), [
      DateTime(2026, 12, 29, 9),
      DateTime(2027, 1, 4, 9),
      DateTime(2027, 1, 29, 9),
    ]);
    expect(p[0].titolo, 'Tra 7 giorni: Affitto');
    expect(p[0].testo, '900,00 € da pagare il 5 gennaio');
    expect(p[1].titolo, 'Scade domani: Affitto');
    expect(p[1].chiave, 'affitto:2027-01-05:1');
    expect(p[1].id, idNotifica('affitto:2027-01-05:1'));
    expect(p[1].id, isNonNegative);
    // mostrato in ritardo, il 2 gennaio: mancano 3 giorni
    expect(p[0].mostratoIl(DateTime(2027, 1, 2, 18)).titolo, 'Tra 3 giorni: Affitto');
  });

  test('pagata in anticipo: niente avvisi per quella data', () {
    final pagato = ScadenzaPromemoria(
      id: 'affitto',
      nome: 'Affitto',
      importoCent: -90000,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 5),
      pagamenti: [DateTime(2027, 1, 2)],
    );
    final p = pianificaPromemoria([pagato], dal: DateTime(2026, 12, 8), al: DateTime(2027, 1, 31));
    expect(p.map((x) => x.scadenza), everyElement(DateTime(2027, 2, 5)));
  });

  test('preavviso scelto, entrate senza avvisi, limite e il giorno stesso', () {
    final netflix = ScadenzaPromemoria(
      id: 'n',
      nome: 'Netflix',
      importoCent: -1399,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 3, 10),
      giorniPreavviso: const [0, 0, -1],
    );
    final stipendio = ScadenzaPromemoria(
      id: 's',
      nome: 'Stipendio',
      importoCent: 200000,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 27),
    );
    final p = pianificaPromemoria(
      [netflix, stipendio],
      dal: DateTime(2026, 12, 1),
      al: DateTime(2027, 6, 30),
      ora: 8,
      massimo: 3,
    );
    expect(p, hasLength(3));
    expect(p.first.quando, DateTime(2026, 12, 10, 8));
    expect(p.first.titolo, 'Scade oggi: Netflix');
    expect(p.first.testo, '13,99 € da pagare oggi, 10 dicembre');
    expect(descriviPreavviso(0), 'Il giorno stesso');
    expect(descriviPreavviso(3), '3 giorni prima');
  });

  test('scadenza finita: nessun avviso dopo la fine', () {
    final rata = ScadenzaPromemoria(
      id: 'r',
      nome: 'Rata',
      importoCent: -15000,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      fine: DateTime(2026, 12, 31),
    );
    final p = pianificaPromemoria([rata], dal: DateTime(2026, 12, 1), al: DateTime(2027, 3, 1));
    expect(p.map((x) => x.scadenza).toSet(), {DateTime(2026, 12, 15)});
  });
}
