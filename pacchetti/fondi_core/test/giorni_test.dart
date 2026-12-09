import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

// Le prove girano anche con TZ=Europe/Rome (CI): qui i giorni del cambio d'ora
// hanno 23 o 25 ore e i conti fatti con le ore sbagliano di un giorno.
void main() {
  test('giorni tra due date a cavallo del cambio dell\'ora', () {
    expect(giorniTra(DateTime(2027, 3, 20), DateTime(2027, 4, 5)), 16);
    expect(giorniTra(DateTime(2027, 4, 5), DateTime(2027, 3, 20)), -16);
    expect(giorniTra(DateTime(2027, 10, 30), DateTime(2027, 11, 1)), 2);
    // l'ora del giorno non conta
    expect(giorniTra(DateTime(2027, 3, 27, 23, 30), DateTime(2027, 3, 28, 0, 10)), 1);
  });

  test('giorno dopo e giorno prima sempre a mezzanotte', () {
    expect(piuGiorni(DateTime(2027, 3, 28), 1), DateTime(2027, 3, 29));
    expect(piuGiorni(DateTime(2027, 3, 29), -1), DateTime(2027, 3, 28));
    expect(piuGiorni(DateTime(2027, 10, 31), 1), DateTime(2027, 11, 1));
    expect(soloGiorno(DateTime(2027, 10, 31, 22, 5)), DateTime(2027, 10, 31));
  });

  test('viaggio di fine marzo: giorni e budget al giorno giusti', () {
    final v = Viaggio(
      id: 'v',
      spaceId: 's',
      nome: 'Pasqua',
      dal: DateTime(2027, 3, 26),
      al: DateTime(2027, 4, 2),
      budgetCent: 80000,
    );
    expect(v.giorni, 8);
  });

  test('garanzia: giorni alla scadenza dopo il cambio dell\'ora', () {
    final g = Garanzia(
      id: 'g',
      spaceId: 's',
      prodotto: 'Telefono',
      dataAcquisto: DateTime(2025, 4, 10),
      scadenza: DateTime(2027, 4, 10),
    );
    expect(g.giorniAllaScadenza(DateTime(2027, 3, 20)), 21);
  });

  test('scadenza pagata oggi nel giorno di 25 ore: la prossima e\' quella dopo', () {
    final s = statoScadenza(
      frequenza: Frequenza.mensile,
      inizio: DateTime(2027, 1, 31),
      pagamenti: [DateTime(2027, 10, 31)],
      oggi: DateTime(2027, 10, 31),
    );
    expect(s.stato, StatoPagamento.inRegola);
    expect(s.prossima, DateTime(2027, 11, 30));
  });
}
