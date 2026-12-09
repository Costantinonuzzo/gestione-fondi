import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final cointestato = ContoStorico(
    id: 'a',
    nome: 'Cointestato',
    tipo: 'corrente',
    condiviso: true,
    saldoInizialeCent: 100000,
    dataSaldoIniziale: DateTime(2026, 11, 1),
  );
  final personale = ContoStorico(
    id: 'b',
    nome: 'Personale',
    tipo: 'corrente',
    condiviso: false,
    saldoInizialeCent: 5000,
    dataSaldoIniziale: DateTime(2026, 12, 3),
  );
  final carta = ContoStorico(
    id: 'c',
    nome: 'Carta di credito',
    tipo: 'carta_credito',
    condiviso: false,
    saldoInizialeCent: 0,
    dataSaldoIniziale: DateTime(2026, 11, 1),
  );
  final movimenti = [
    MovimentoGiorno('a', DateTime(2026, 11, 15), -20000), // prima del periodo mostrato
    MovimentoGiorno('a', DateTime(2026, 12, 2), 50000),
    MovimentoGiorno('a', DateTime(2026, 12, 2), -1000),
    MovimentoGiorno('b', DateTime(2026, 12, 4), -500),
    MovimentoGiorno('b', DateTime(2026, 12, 1), -9999), // prima della partenza: non conta
    MovimentoGiorno('c', DateTime(2026, 12, 5), -3000),
  ];

  test('saldi giorno per giorno, totale e spazi', () {
    final a = AndamentoSaldi.calcola(
      conti: [cointestato, personale, carta],
      movimenti: movimenti,
      dal: DateTime(2026, 12, 1),
      al: DateTime(2026, 12, 5, 18),
    );
    expect(a.giorni, hasLength(5));
    expect(a.perConto['a'], [80000, 129000, 129000, 129000, 129000]);
    expect(a.perConto['b'], [null, null, 5000, 4500, 4500]);
    expect(a.perConto['c'], [0, 0, 0, 0, -3000]);
    // prima della partenza del personale il totale usa il suo saldo di partenza
    expect(a.totale, [85000, 134000, 134000, 133500, 130500]);
    expect(a.condiviso, [80000, 129000, 129000, 129000, 129000]);
    expect(a.personale, [5000, 5000, 5000, 4500, 1500]);
    expect((a.attuale, a.iniziale, a.variazione), (130500, 85000, 45500));
    expect(a.totaleAl(DateTime(2026, 12, 2, 9)), 134000);
    expect(a.variazioneConto('b'), -500);
    final comp = a.composizione();
    expect((comp.attivita, comp.passivita), (133500, -3000));
  });

  test('gruppi del patrimonio: liquidità, beni, crediti e debiti', () {
    ContoStorico conto(String id, String tipo, int saldo) => ContoStorico(
          id: id,
          nome: id,
          tipo: tipo,
          condiviso: false,
          saldoInizialeCent: saldo,
          dataSaldoIniziale: DateTime(2026, 1, 1),
        );
    final a = AndamentoSaldi.calcola(
      conti: [
        conto('mutuo', 'prestito', -12000000),
        conto('auto', 'investimenti', 900000),
        conto('conto', 'corrente', 250000),
        conto('amico', 'prestito', 20000),
        conto('carta', 'carta_credito', -3000),
        conto('carta2', 'carta_credito', 0),
      ],
      movimenti: [MovimentoGiorno('auto', DateTime(2026, 6, 1), -100000)],
      dal: DateTime(2026, 12, 1),
      al: DateTime(2026, 12, 2),
    );
    expect(a.perGruppo(), {
      GruppoPatrimonio.liquidita: 250000,
      GruppoPatrimonio.investimenti: 800000,
      GruppoPatrimonio.crediti: 20000,
      GruppoPatrimonio.debiti: -12003000,
    });
    expect(a.perGruppo().keys.first, GruppoPatrimonio.liquidita);
    expect(gruppoConto('salvadanaio', 100), GruppoPatrimonio.liquidita);
    expect(tipiNonLiquidi, {'investimenti', 'prestito'});
  });

  test('periodo prima di ogni conto: nessun valore', () {
    final a = AndamentoSaldi.calcola(
      conti: [personale],
      movimenti: movimenti,
      dal: DateTime(2026, 11, 30),
      al: DateTime(2026, 12, 4),
    );
    expect(a.totale, [null, null, null, 5000, 4500]);
    expect(a.iniziale, 5000);
    expect(
        AndamentoSaldi.calcola(
                conti: [], movimenti: [], dal: DateTime(2026, 12, 1), al: DateTime(2026, 12, 2))
            .attuale,
        isNull);
  });

  test('giorni tra due date, anche col cambio dell\'ora', () {
    final g = elencoGiorni(DateTime(2026, 3, 28), DateTime(2026, 3, 30, 23));
    expect(g, [DateTime(2026, 3, 28), DateTime(2026, 3, 29), DateTime(2026, 3, 30)]);
  });
}
