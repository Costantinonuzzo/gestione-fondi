import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('scaglioni 2026: 23% fino a 28.000, 33% fino a 50.000, 43% oltre', () {
    expect(irpefLorda(2800000), 644000);
    expect(irpefLorda(5000000), 644000 + 726000);
    expect(irpefLorda(6000000), 644000 + 726000 + 430000);
    expect(irpefLorda(0), 0);
    expect(aliquotaScaglione(2000000), 0.23);
    expect(aliquotaScaglione(3000000), 0.33);
    expect(aliquotaScaglione(9000000), 0.43);
  });

  test('detrazione per lavoro dipendente per fasce, con i 65 euro tra 25.000 e 35.000', () {
    expect(detrazioneLavoroDipendente(1200000), 195500);
    expect(detrazioneLavoroDipendente(2000000), 191000 + 73231); // 1.190 x 8.000 / 13.000 = 732,31
    expect(detrazioneLavoroDipendente(3000000), 173636 + 6500); // 1.910 x 20.000 / 22.000 = 1.736,36 + 65
    expect(detrazioneLavoroDipendente(4000000), 86818); // 1.910 x 10.000 / 22.000
    expect(detrazioneLavoroDipendente(5000001), 0);
    expect(detrazioneLavoroDipendente(0), 0);
  });

  test('taglio del cuneo: somma non tassata fino a 20.000 e ulteriore detrazione fino a 40.000', () {
    expect(bonusCuneo(800000), 56800); // 7,1%
    expect(bonusCuneo(1200000), 63600); // 5,3%
    expect(bonusCuneo(1800000), 86400); // 4,8%
    expect(bonusCuneo(2000001), 0);
    expect(ulterioreDetrazioneCuneo(2000000), 0);
    expect(ulterioreDetrazioneCuneo(2500000), 100000);
    expect(ulterioreDetrazioneCuneo(3200000), 100000);
    expect(ulterioreDetrazioneCuneo(3600000), 50000);
    expect(ulterioreDetrazioneCuneo(4000000), 0);
  });

  test('trattamento integrativo: 1.200 euro sotto i 15.000 se l\'imposta supera la detrazione meno 75', () {
    expect(trattamentoIntegrativo(1200000, irpefLordaCent: 250000, detrazioneLavoroCent: 195500), 120000);
    expect(trattamentoIntegrativo(800000, irpefLordaCent: 180000, detrazioneLavoroCent: 195500), 0);
    // tra 15.000 e 28.000: la differenza, se le detrazioni superano l'imposta
    expect(trattamentoIntegrativo(2000000, irpefLordaCent: 150000, detrazioneLavoroCent: 200000), 50000);
    expect(trattamentoIntegrativo(2000000, irpefLordaCent: 400000, detrazioneLavoroCent: 200000), 0);
    expect(trattamentoIntegrativo(3000000, irpefLordaCent: 100000, detrazioneLavoroCent: 200000), 0);
  });

  test('RAL 30.000 in 13 mensilita\': circa 1.806 euro netti al mese', () {
    final n = calcolaNettoDipendente(3000000);
    expect(n.contributiCent, 275700);
    expect(n.imponibileCent, 2724300);
    expect(n.irpefLordaCent, 626589);
    expect(n.detrazioneLavoroCent, 204429); // 1.910 + 1.190 x 757 / 13.000 + 65 = 2.044,29
    expect(n.ulterioreDetrazioneCent, 100000);
    expect(n.bonusCent, 0);
    expect(n.trattamentoIntegrativoCent, 0);
    expect(n.addizionaliCent, 54486);
    expect(n.irpefNettaCent, 322160);
    expect(n.nettoAnnuoCent, 2347654);
    expect(n.nettoMensileCent, 180588);
    expect(n.aliquotaMarginale, 0.23);
    expect(n.trattenutaEffettiva, closeTo(0.217, 0.001));
    // in 14 mensilita' lo stesso netto annuo diviso 14
    expect(calcolaNettoDipendente(3000000, mensilita: 14).nettoMensileCent, 2347654 ~/ 14);
  });

  test('RAL bassa: bonus del cuneo e trattamento integrativo alzano il netto', () {
    final n = calcolaNettoDipendente(1200000, addizionali: 0);
    expect(n.imponibileCent, 1089720);
    expect(n.bonusCent, 57755);
    expect(n.trattamentoIntegrativoCent, 120000);
    expect(n.irpefNettaCent, 250636 - 195500);
    expect(n.nettoAnnuoCent, 1200000 - 110280 - 55136 + 57755 + 120000);
    // il netto non scende mai sotto zero con l'IRPEF: detrazioni oltre l'imposta
    expect(calcolaNettoDipendente(500000).irpefNettaCent, 0);
    expect(calcolaNettoDipendente(0).nettoMensileCent, 0);
  });

  test('dal netto al lordo: la RAL trovata da\' almeno quel netto, quella sotto no', () {
    final ral = lordoPerNetto(180000);
    expect(ral % 100, 0);
    expect(calcolaNettoDipendente(ral).nettoMensileCent, greaterThanOrEqualTo(180000));
    expect(calcolaNettoDipendente(ral - 10000).nettoMensileCent, lessThan(180000));
    expect(lordoPerNetto(0), 0);
  });
}
