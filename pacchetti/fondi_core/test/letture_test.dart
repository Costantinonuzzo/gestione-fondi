import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

LetturaContatore l(DateTime d, double v, {int? prezzo}) => LetturaContatore(
    id: '${d.toIso8601String()}-$v', data: d, lettura: v, unita: 'kWh', costoUnitarioMillesimi: prezzo);

void main() {
  test('unità per voce', () {
    expect(unitaPerVoce('utenze.gas'), 'Smc');
    expect(unitaPerVoce('utenze.acqua'), 'm3');
    expect(unitaPerVoce('utenze.luce'), 'kWh');
    expect(unitaPerVoce(null), 'kWh');
    expect(nomeUnita('m3'), 'm³');
  });

  test('consumi tra le letture, media, stima annua, confronto con l\'anno prima', () {
    // 10 kWh al giorno nel 2025, 12 al giorno nell'ultimo bimestre 2026
    final letture = [
      l(DateTime(2025, 1, 1), 1000),
      l(DateTime(2025, 3, 1), 1590), // 59 giorni
      l(DateTime(2025, 7, 1), 2800), // 122 giorni
      l(DateTime(2026, 1, 1), 4640), // 184 giorni
      l(DateTime(2026, 3, 1), 5348), // 59 giorni x 12
    ]..shuffle();
    final a = analizzaConsumi(letture, unita: 'kWh', oggi: DateTime(2026, 3, 10));
    expect(a.letture.first.data, DateTime(2026, 3, 1));
    expect(a.periodi.map((p) => p.giorni), [59, 122, 184, 59]);
    expect(a.periodi.last.alGiorno, closeTo(12, 1e-9));
    // ultimo anno: 1210 + 1840 + 708 kWh in 365 giorni
    expect(a.alGiorno, closeTo((1210 + 1840 + 708) / 365, 1e-9));
    expect(a.stimaAnnua, closeTo(3758, 1e-6));
    expect(a.variazione, closeTo(0.2, 1e-9));
    expect(a.variazioneSuAnnoPrima, isTrue);
    expect(a.costoUnitarioMillesimi, isNull);
    // gennaio 2026: 31 giorni a 12 kWh
    expect(a.perMese()[DateTime(2026, 1)], closeTo(31 * 12, 1e-9));
    expect(a.perMese()[DateTime(2025, 2)], closeTo(28 * 10, 1e-9));
  });

  test('prezzo dalla lettura o stimato dalle bollette; contatore sostituito', () {
    final conPrezzo = analizzaConsumi([
      l(DateTime(2026, 1, 1), 100, prezzo: 250),
      l(DateTime(2026, 2, 1), 410, prezzo: 287),
    ], unita: 'kWh');
    expect(conPrezzo.costoUnitarioMillesimi, 287);
    expect(conPrezzo.costoDaBollette, isFalse);
    // 310 kWh in 31 giorni = 10 al giorno, 3650 all'anno a 0,287 = 1.047,55 euro
    expect(conPrezzo.costoAnnuoCent, 104755);
    expect(conPrezzo.variazione, isNull);

    // un anno a 10 kWh al giorno, bollette da 60 euro ogni due mesi
    final letture = [
      for (var m = 0; m <= 12; m += 2)
        l(DateTime(2025, 1 + m, 1), 1000.0 + DateTime(2025, 1 + m, 1).difference(DateTime(2025)).inDays * 10)
    ];
    final bollette = [for (var m = 2; m <= 12; m += 2) (DateTime(2025, 1 + m, 20), 6000)];
    final stimato = analizzaConsumi(letture, unita: 'kWh', pagamenti: bollette, oggi: DateTime(2026, 6, 1));
    expect(stimato.costoDaBollette, isTrue);
    // 360 euro per 3650 kWh: circa 0,099 euro/kWh
    expect(stimato.costoUnitarioMillesimi, 99);

    final cambio = analizzaConsumi([
      l(DateTime(2026, 1, 1), 9000),
      l(DateTime(2026, 2, 1), 50),
      l(DateTime(2026, 3, 1), 330),
    ], unita: 'kWh');
    expect(cambio.cambiContatore, 1);
    expect(cambio.periodi.single.consumo, 280);
  });
}
