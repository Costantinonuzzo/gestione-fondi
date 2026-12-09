import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('tassi Revolut per piano: fasce di saldo e conti cointestati', () {
    final standard = scaglioniRevolut(PianoRevolut.standard);
    // 3.000 € al 2,50% e 2.000 € all'1%
    expect(lordoAnnuo(500000, standard), closeTo(7500 + 2000, 1e-9));
    expect(tassoMedio(500000, standard), closeTo(1.9, 1e-9));
    expect(lordoAnnuo(200000, standard), closeTo(5000, 1e-9));
    expect(lordoAnnuo(1000000, scaglioniRevolut(PianoRevolut.premium)), closeTo(15000 + 5000, 1e-9));
    expect(lordoAnnuo(2000000, scaglioniRevolut(PianoRevolut.metal)), closeTo(50000, 1e-9));
    expect(lordoAnnuo(20000000, scaglioniRevolut(PianoRevolut.ultra)), closeTo(275000 + 250000, 1e-9));
    expect(scaglioniRevolut(PianoRevolut.standard, cointestato: true).single.tassoLordo, 1.5);
    expect(scaglioniRevolut(PianoRevolut.metal, cointestato: true).single.tassoLordo, 2.5);
    expect(lordoAnnuo(-100, standard), 0);
    expect(PianoRevolut.daNome('metal'), PianoRevolut.metal);
    expect(giorniAnno(2026), 365);
    expect(giorniAnno(2028), 366);
  });

  test('ogni giorno sul saldo di fine giornata, accredito il giorno dopo al netto del 26%', () {
    final metal = scaglioniRevolut(PianoRevolut.metal);
    // 10.000 € dal primo dicembre: 0,68 € lordi al giorno
    final mesi = calcolaInteressiDeposito(
      dal: DateTime(2026, 12, 1),
      saldoInizialeCent: 1000000,
      movimenti: const {},
      scaglioni: metal,
      oggi: DateTime(2026, 12, 11),
    );
    final dicembre = mesi.single;
    expect(dicembre.accrediti, 10); // dall'1 al 10 dicembre, accreditati dal 2 all'11
    expect(dicembre.ultimoAccredito, DateTime(2026, 12, 11));
    // lordo di 10 giorni: 10.000 x 2,5% / 365 x 10 = 6,849 € (piu' un niente di interessi sugli interessi)
    expect(dicembre.lordiCent, inInclusiveRange(684, 685));
    expect(dicembre.ritenutaCent, (dicembre.lordiCent * 0.26).floor());
    expect(dicembre.nettiCent, dicembre.lordiCent - dicembre.ritenutaCent);

    // oggi stesso non si accredita nulla
    expect(
      calcolaInteressiDeposito(
        dal: DateTime(2026, 12, 9),
        saldoInizialeCent: 1000000,
        movimenti: const {},
        scaglioni: metal,
        oggi: DateTime(2026, 12, 9),
      ),
      isEmpty,
    );
  });

  test('versamenti, prelievi, cambio di mese e importi piccoli che si accumulano', () {
    final metal = scaglioniRevolut(PianoRevolut.metal);
    final mesi = calcolaInteressiDeposito(
      dal: DateTime(2026, 11, 28),
      saldoInizialeCent: 0,
      movimenti: {
        DateTime(2026, 11, 28): 500000, // versati 5.000 €
        DateTime(2026, 12, 3): -500000, // ritirati tutti il 3 dicembre
      },
      scaglioni: metal,
      oggi: DateTime(2026, 12, 10),
    );
    // maturano dal 28 novembre al 2 dicembre: 5 giorni; il giorno del prelievo il saldo e' quasi zero
    expect(mesi.map((m) => (m.anno, m.mese, m.accrediti)), [(2026, 11, 2), (2026, 12, 3)]);
    expect(mesi.first.ultimoAccredito, DateTime(2026, 11, 30));
    final lordi = mesi.fold(0, (t, m) => t + m.lordiCent);
    expect(lordi, inInclusiveRange(170, 172)); // 5.000 x 2,5% / 365 x 5 = 1,71 €

    // 10 €: 0,07 centesimi al giorno, accreditati quando arrivano a 0,01 €
    final piccoli = calcolaInteressiDeposito(
      dal: DateTime(2026, 1, 1),
      saldoInizialeCent: 1000,
      movimenti: const {},
      scaglioni: metal,
      oggi: DateTime(2027, 1, 1),
    );
    final totale = piccoli.fold(0, (t, m) => t + m.lordiCent);
    expect(totale, 25); // 10 € x 2,5% = 0,25 € in un anno
    expect(piccoli.fold(0, (t, m) => t + m.ritenutaCent), 6); // 26% di 25 centesimi, arrotondato in giu'
  });

  test('saldo previsto: senza versamenti gli interessi si sommano ogni giorno', () {
    final metal = scaglioniRevolut(PianoRevolut.metal);
    final saldi = saldiPrevistiDeposito(dal: DateTime(2026, 12, 9), saldoCent: 1000000, scaglioni: metal);
    expect(saldi, hasLength(366));
    expect(saldi.first, 1000000);
    expect(saldi[1], 1000000 + 68 - 17); // 0,68 € lordi del primo giorno, il giorno dopo
    // in un anno: 2,50% al netto del 26% = 185 €, piu' gli interessi sugli interessi
    expect(saldi.last - saldi.first, inInclusiveRange(18500, 18700));
    for (var i = 1; i < saldi.length; i++) {
      expect(saldi[i], greaterThanOrEqualTo(saldi[i - 1]));
    }
    // stessi conti degli interessi accreditati
    final mesi = calcolaInteressiDeposito(
      dal: DateTime(2026, 12, 9),
      saldoInizialeCent: 1000000,
      movimenti: const {},
      scaglioni: metal,
      oggi: DateTime(2027, 3, 9),
    );
    final giorni = giorniTra(DateTime(2026, 12, 9), DateTime(2027, 3, 9));
    expect(saldi[giorni] - saldi.first, mesi.fold<int>(0, (t, m) => t + m.nettiCent));
    expect(
        saldiPrevistiDeposito(dal: DateTime(2026, 12, 9), saldoCent: 0, scaglioni: metal, giorni: 30).toSet(),
        {0});
  });
}
