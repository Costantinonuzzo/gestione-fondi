import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('interessi netti di un anno per piano con lo stesso saldo', () {
    // 10.000 €: Standard 2,5% fino a 3.000 poi 1% = 75 + 70 = 145 lordi -> 107,30 netti
    expect(interessiNettiAnnuiCent(1000000, PianoRevolut.standard), 10730);
    expect(interessiNettiAnnuiCent(1000000, PianoRevolut.plus), 10730);
    // Premium 2,5% fino a 6.000 poi 1,25% = 150 + 50 = 200 -> 148
    expect(interessiNettiAnnuiCent(1000000, PianoRevolut.premium), 14800);
    // Metal 2,5% su tutto = 250 -> 185
    expect(interessiNettiAnnuiCent(1000000, PianoRevolut.metal), 18500);
    // Ultra 2,75% = 275 -> 203,50
    expect(interessiNettiAnnuiCent(1000000, PianoRevolut.ultra), 20350);
    // cointestato Metal 2,5% unico
    expect(interessiNettiAnnuiCent(1000000, PianoRevolut.metal, cointestato: true), 18500);
    expect(interessiNettiAnnuiCent(0, PianoRevolut.metal), 0);
  });

  test('confronto: con 10.000 € nessun canone si ripaga, con 30.000 € Metal si\'', () {
    final dieci = confrontaPianiRevolut(1000000);
    expect(dieci.first.piano, PianoRevolut.standard);
    expect(dieci.first.risultatoCent, 10730);
    final metal = dieci.singleWhere((c) => c.piano == PianoRevolut.metal);
    expect(metal.canoneAnnoCent, 19188); // 15,99 € x 12
    expect(metal.inPiuDiStandardCent, 7770);
    expect(metal.siRipaga, isFalse);
    expect(metal.risultatoCent, 18500 - 19188);
    expect(dieci.last.piano, PianoRevolut.ultra);

    final trenta = confrontaPianiRevolut(3000000);
    // Standard: 75 + 270 = 345 -> 255,30; Metal: 750 -> 555 (+299,70 > 191,88)
    final m = trenta.singleWhere((c) => c.piano == PianoRevolut.metal);
    expect(m.inPiuDiStandardCent, 55500 - 25530);
    expect(m.siRipaga, isTrue);
    expect(m.tassoMedio, 2.5);
  });

  test('saldo di pareggio: dove gli interessi in piu\' ripagano il canone', () {
    expect(saldoDiPareggioRevolut(PianoRevolut.standard), 0);
    expect(saldoDiPareggioRevolut(PianoRevolut.plus), isNull);
    // Metal: 1,5% x 0,74 sul saldo oltre 3.000 = 191,88 -> 3.000 + 17.286 = 20.286, arrotondato ai 100 €
    expect(saldoDiPareggioRevolut(PianoRevolut.metal), 2030000);
    // cointestato: 1% x 0,74 su tutto -> 25.930
    expect(saldoDiPareggioRevolut(PianoRevolut.metal, cointestato: true), 2600000);
    final premium = saldoDiPareggioRevolut(PianoRevolut.premium)!;
    expect(premium, greaterThan(5000000));
    expect(premium, lessThan(5500000));
    final ultra = saldoDiPareggioRevolut(PianoRevolut.ultra)!;
    expect(ultra, greaterThan(5300000));
    expect(ultra, lessThan(5400000));
  });

  test('canoni mensili del listino', () {
    expect(canoneMensileRevolutCent(PianoRevolut.standard), 0);
    expect(canoneMensileRevolutCent(PianoRevolut.plus), 399);
    expect(canoneMensileRevolutCent(PianoRevolut.premium), 999);
    expect(canoneMensileRevolutCent(PianoRevolut.metal), 1599);
    expect(canoneMensileRevolutCent(PianoRevolut.ultra), 5500);
  });
}
