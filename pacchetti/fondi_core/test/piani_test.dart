import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final dicembre = DateTime(2026, 12);

  test('budget: stato e proiezione a fine mese', () {
    AndamentoBudget b(int limite, int speso, DateTime oggi) =>
        AndamentoBudget(limiteCent: limite, spesoCent: speso, mese: dicembre, oggi: oggi);

    final calmo = b(30000, 5000, DateTime(2026, 12, 10));
    expect(calmo.stato, StatoBudget.ok);
    expect(calmo.previstoCent, 15500); // 50 € in 10 giorni -> 155 € in 31
    expect(calmo.restanteCent, 25000);

    // poco speso ma troppo in fretta
    final veloce = b(30000, 15000, DateTime(2026, 12, 10));
    expect(veloce.stato, StatoBudget.attenzione);
    expect(veloce.previstoCent, 46500);

    expect(b(30000, 24000, DateTime(2026, 12, 28)).stato, StatoBudget.attenzione); // 80%
    expect(b(30000, 30001, DateTime(2026, 12, 28)).stato, StatoBudget.superato);
    expect(b(30000, 30000, DateTime(2026, 12, 31)).stato, StatoBudget.attenzione);
    // nei primi giorni niente proiezione
    expect(b(30000, 9000, DateTime(2026, 12, 2)).previstoCent, 9000);
    expect(b(30000, 9000, DateTime(2026, 12, 2)).stato, StatoBudget.ok);
    // mese passato: conta solo lo speso
    final novembre = AndamentoBudget(
      limiteCent: 30000,
      spesoCent: 20000,
      mese: DateTime(2026, 11),
      oggi: DateTime(2026, 12, 8),
    );
    expect(novembre.previstoCent, 20000);
    expect(novembre.stato, StatoBudget.ok);
    expect(b(0, 100, DateTime(2026, 12, 10)).stato, StatoBudget.superato);
  });

  test('limite suggerito: media arrotondata ai 5 euro', () {
    expect(limiteSuggerito([31000, 28000, 35500]), 31500);
    expect(limiteSuggerito([10000]), 10000);
    expect(limiteSuggerito([1]), 500);
    expect(limiteSuggerito([]), isNull);
    expect(limiteSuggerito([0, 0]), isNull);
  });

  test('obiettivo: quanto al mese e se si e\' in ritardo', () {
    final o = AndamentoObiettivo(
      obiettivoCent: 300000,
      versatoCent: 60000,
      scadenza: DateTime(2027, 5, 31),
      inizio: DateTime(2026, 6, 1),
      oggi: DateTime(2026, 12, 8),
    );
    expect(o.mesiRimasti, 6); // dicembre .. maggio
    expect(o.alMeseCent, 40000);
    expect(o.quota, closeTo(0.2, 1e-9));
    expect(o.attesoOggiCent, greaterThan(150000));
    expect(o.inRitardo, isTrue);

    final senzaData =
        AndamentoObiettivo(obiettivoCent: 100000, versatoCent: 120000, oggi: DateTime(2026, 12, 8));
    expect(senzaData.raggiunto, isTrue);
    expect(senzaData.quota, 1);
    expect(senzaData.alMeseCent, isNull);
    expect(senzaData.mancanteCent, 0);
    expect(senzaData.inRitardo, isFalse);

    final ultimoMese = AndamentoObiettivo(
      obiettivoCent: 100000,
      versatoCent: 0,
      scadenza: DateTime(2026, 12, 5),
      oggi: DateTime(2026, 12, 8),
    );
    expect(ultimoMese.scaduto, isTrue);
    expect(ultimoMese.mesiRimasti, 1);
    expect(ultimoMese.alMeseCent, 100000);
  });

  test('budget con riporto: avanzi e sforamenti dei mesi passati', () {
    expect(riportoBudget(30000, const []), 0);
    expect(riportoBudget(30000, const [25000, 32000]), 3000);
    expect(riportoBudget(10000, const [15000]), -5000);
    // contano solo gli ultimi 12 mesi
    expect(riportoBudget(1000, List.filled(20, 0)), 12000);
  });
}
