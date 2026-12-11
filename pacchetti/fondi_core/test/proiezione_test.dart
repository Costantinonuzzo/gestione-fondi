import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('senza tasso ne\' inflazione il capitale e\' solo quello versato', () {
    final p = proiettaRisparmio(capitaleCent: 100000, versamentoMensileCent: 10000, inflazione: 0);
    expect(p.map((x) => x.anni), [1, 3, 5, 10]);
    expect(p[0].capitaleCent, 100000 + 120000);
    expect(p[0].versatoCent, 220000);
    expect(p[0].interessiNettiCent, 0);
    expect(p[3].capitaleCent, 100000 + 1200000);
    expect(p[3].valoreRealeCent, 1300000);
    expect(p[3].perditaInflazioneCent, 0);
  });

  test('interessi composti al netto del 26% e valore reale con l\'inflazione', () {
    // 10.000 € al 2,50% lordo = 1,85% netto, capitalizzato ogni mese
    final p = proiettaRisparmio(capitaleCent: 1000000, tassoLordo: 2.5, inflazione: 2.0, anni: [1, 10]);
    expect(p[0].capitaleCent, closeTo(1000000 * 1.01866, 50)); // (1 + 0,0185/12)^12
    expect(p[0].interessiNettiCent, closeTo(18660, 50));
    expect(p[0].valoreRealeCent, closeTo(p[0].capitaleCent / 1.02, 2));
    expect(p[0].cresceDavvero, isFalse); // 1,85% netto non batte il 2% di inflazione
    expect(p[1].capitaleCent, closeTo(1000000 * 1.2030, 200)); // (1 + 0,0185/12)^120
    expect(p[1].valoreRealeCent, closeTo(p[1].capitaleCent / 1.21899, 200));
    expect(p[1].perditaInflazioneCent, greaterThan(0));
  });

  test('rendimento reale: tasso netto meno inflazione, con la formula esatta', () {
    expect(rendimentoReale(2.5, inflazione: 0), closeTo(1.85, 0.001));
    expect(rendimentoReale(2.5, inflazione: 2.0), closeTo((1.0185 / 1.02 - 1) * 100, 0.001));
    expect(rendimentoReale(2.5, inflazione: 5.5), lessThan(-3));
    expect(rendimentoReale(0, inflazione: 2.0), closeTo(-1.96, 0.01));
    expect(anniPerRaddoppioPrezzi(2.0), closeTo(35.0, 0.1));
    expect(anniPerRaddoppioPrezzi(0), isNull);
  });

  test('i dati ISTAT usati sono quelli di novembre 2026', () {
    expect(inflazioneUltimaIstat, 5.5);
    expect(inflazioneDiFondoIstat, 1.8);
    expect(inflazioneIstatAggiornataAl, 'novembre 2026');
  });

  test('proiezione: anni ripetuti o non positivi non fanno perdere gli altri punti', () {
    final punti = proiettaRisparmio(capitaleCent: 100000, versamentoMensileCent: 10000, anni: [1, 1, 5, 0]);
    expect(punti.map((p) => p.anni), [1, 5]);
    expect(proiettaRisparmio(capitaleCent: 100000, versamentoMensileCent: 0, anni: [0, -2]), isEmpty);
  });
}
