import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('rata alla francese: 100.000 € al 3% per 20 anni fa 554,60 € al mese', () {
    expect(rataFrancese(10000000, 3, 240), 55460);
    expect(rataFrancese(1200000, 0, 12), 100000); // a tasso zero e' capitale / mesi
    expect(rataFrancese(0, 3, 240), 0);
    expect(() => rataFrancese(1000, 3, 0), throwsArgumentError);
  });

  test('mesi per estinguere: l\'inverso della rata, null se la rata non copre gli interessi', () {
    expect(mesiPerEstinguere(10000000, 3, 55460), 240);
    expect(mesiPerEstinguere(1200000, 0, 100000), 12);
    expect(mesiPerEstinguere(10000000, 3, 25000), isNull); // 250 € = interessi del mese
    expect(mesiPerEstinguere(0, 3, 100), 0);
  });

  test('piano di ammortamento: interessi che calano, capitale che sale, ultima rata che chiude', () {
    final p =
        pianoAmmortamento(capitaleCent: 10000000, tassoAnnuo: 3, mesi: 240, primaRata: DateTime(2027, 1, 31));
    expect(p.mesi, 240);
    expect(p.rataCent, 55460);
    final prima = p.righe.first;
    expect(prima.interessiCent, 25000); // 100.000 x 3% / 12
    expect(prima.capitaleCent, 30460);
    expect(prima.residuoCent, 10000000 - 30460);
    expect(prima.data, DateTime(2027, 1, 31));
    expect(p.righe[1].data, DateTime(2027, 2, 28)); // febbraio e' piu' corto
    expect(p.righe[2].data, DateTime(2027, 3, 31));
    expect(p.righe.last.residuoCent, 0);
    expect(p.righe.last.rataCent, closeTo(55460, 200)); // l'ultima aggiusta gli arrotondamenti
    expect(p.totaleCent, p.capitaleCent + p.interessiCent);
    expect(p.interessiCent, closeTo(3310400, 300)); // 240 x 554,60 - 100.000 = 33.104
    for (var k = 1; k < p.righe.length; k++) {
      expect(p.righe[k].interessiCent, lessThanOrEqualTo(p.righe[k - 1].interessiCent));
      expect(p.righe[k].capitaleCent + p.righe[k].residuoCent, p.righe[k - 1].residuoCent);
    }
    expect(p.fine, DateTime(2046, 12, 31));
  });

  test('piano dalla sola rata: i mesi vengono di conseguenza', () {
    final p = pianoAmmortamento(
        capitaleCent: 1000000, tassoAnnuo: 6, rataCent: 20000, primaRata: DateTime(2027, 1, 5));
    expect(p.mesi, 58); // ln(1 - 50/200) / ln(1 + 0,005)
    expect(p.righe.last.residuoCent, 0);
    expect(p.righe.last.rataCent, lessThan(20000));
    expect(
      () =>
          pianoAmmortamento(capitaleCent: 1000000, tassoAnnuo: 6, rataCent: 5000, primaRata: DateTime(2027)),
      throwsArgumentError,
    );
  });

  test('residuo, prossima rata, interessi che restano e riassunto per anno', () {
    final p =
        pianoAmmortamento(capitaleCent: 1200000, tassoAnnuo: 4, mesi: 24, primaRata: DateTime(2026, 2, 1));
    expect(p.residuoAl(DateTime(2026, 1, 15)), 1200000); // prima della prima rata
    expect(p.residuoAl(DateTime(2026, 2, 1)), p.righe[0].residuoCent); // il giorno della rata conta
    expect(p.prossima(DateTime(2026, 2, 1))!.numero, 2);
    expect(p.prossima(DateTime(2028, 6, 1)), isNull);
    expect(p.interessiDopo(DateTime(2025)), p.interessiCent);
    expect(p.interessiDopo(DateTime(2030)), 0);
    final anni = p.perAnno();
    expect(anni.map((a) => a.anno), [2026, 2027, 2028]);
    expect(anni[0].rateCent, p.righe.take(11).fold(0, (t, r) => t + r.rataCent));
    expect(anni[0].residuoCent, p.righe[10].residuoCent);
    expect(anni.last.residuoCent, 0);
    expect(anni.fold(0, (t, a) => t + a.interessiCent), p.interessiCent);
  });

  test('TAEG: senza spese e\' il tasso composto, con le spese sale', () {
    final p =
        pianoAmmortamento(capitaleCent: 10000000, tassoAnnuo: 3, mesi: 240, primaRata: DateTime(2027, 1, 31));
    // (1 + 0,03/12)^12 - 1 = 3,04%; i giorni veri dei mesi spostano di poco
    expect(taegPrestito(p, erogazione: DateTime(2026, 12, 31)), closeTo(3.04, 0.03));
    final conSpese =
        taegPrestito(p, erogazione: DateTime(2026, 12, 31), speseInizialiCent: 150000, speseMensiliCent: 300);
    expect(conSpese, greaterThan(3.2));
    expect(conSpese, lessThan(3.6));
    expect(taegDaFlussi([Flusso(DateTime(2027), 100), Flusso(DateTime(2028), 100)]), isNull);
    expect(taegDaFlussi(const []), isNull);
  });

  test('TAEG dalle rate pagate davvero, con il residuo di oggi come chiusura', () {
    final p =
        pianoAmmortamento(capitaleCent: 1000000, tassoAnnuo: 5, mesi: 36, primaRata: DateTime(2026, 2, 10));
    final pagamenti = [for (final r in p.righe.take(10)) (r.data, r.rataCent)];
    final taeg = taegDaiPagamenti(
      erogatoCent: 1000000,
      erogazione: DateTime(2026, 1, 10),
      pagamenti: pagamenti,
      residuoCent: p.righe[9].residuoCent,
      oggi: DateTime(2026, 11, 10),
    );
    expect(taeg, closeTo(5.12, 0.05)); // (1 + 0,05/12)^12 - 1
    expect(
      taegDaiPagamenti(
          erogatoCent: 1,
          erogazione: DateTime(2026),
          pagamenti: const [],
          residuoCent: 1,
          oggi: DateTime(2026)),
      isNull,
    );
  });

  test('estinzione anticipata parziale: meno interessi e meno mesi, con la stessa rata', () {
    final p =
        pianoAmmortamento(capitaleCent: 10000000, tassoAnnuo: 3, mesi: 240, primaRata: DateTime(2027, 1, 31));
    final oggi = DateTime(2030, 6, 15); // pagate 41 rate
    final e = estinzioneAnticipata(p, oggi: oggi, extraCent: 2000000, tassoDepositoLordo: 2.5);
    expect(e.versatoCent, 2000000);
    expect(e.totale, isFalse);
    expect(e.mesiInMeno, greaterThan(40));
    expect(e.mesiInMeno, lessThan(70));
    expect(e.interessiRisparmiatiCent, greaterThan(800000));
    expect(e.interessiRisparmiatiCent, lessThan(1200000));
    expect(e.nuovaFine!.isBefore(p.fine!), isTrue);
    expect(e.penaleCent, 0);
    // 20.000 € all'1,85% netto per 199 mesi: circa 7.200 €
    expect(e.rendimentoDepositoCent, closeTo(720000, 60000));
    expect(e.conviene, isTrue); // al 3% il mutuo costa piu' dell'1,85% netto
    expect(e.guadagnoCent, e.interessiRisparmiatiCent - e.rendimentoDepositoCent);
  });

  test('estinzione totale, penale e deposito che rende di piu\' del prestito', () {
    final p =
        pianoAmmortamento(capitaleCent: 1000000, tassoAnnuo: 1, mesi: 120, primaRata: DateTime(2027, 1, 1));
    final oggi = DateTime(2027, 6, 15);
    final e =
        estinzioneAnticipata(p, oggi: oggi, extraCent: 5000000, penalePercento: 1, tassoDepositoLordo: 4);
    expect(e.totale, isTrue);
    expect(e.versatoCent, p.residuoAl(oggi));
    expect(e.nuovaFine, isNull);
    expect(e.mesiInMeno, 114);
    expect(e.interessiRisparmiatiCent, p.interessiDopo(oggi));
    expect(e.penaleCent, (e.versatoCent * 0.01).round());
    expect(e.conviene, isFalse); // 2,96% netto sul deposito batte l'1% del prestito
  });

  test('quota della rata sulle entrate e capitale sostenibile', () {
    expect(quotaRata(60000, 200000), 30);
    expect(quotaRata(60000, 0), isNull);
    expect(livelloRata(25), LivelloRata.leggera);
    expect(livelloRata(33), LivelloRata.pesante);
    expect(livelloRata(40), LivelloRata.eccessiva);
    // con 2.000 € al mese, rata al 30% = 600 €, al 3% per 20 anni: circa 108.200 €
    final c = capitaleSostenibile(200000, 3, 240);
    expect(c, closeTo(10818000, 2000));
    expect(rataFrancese(c, 3, 240), closeTo(60000, 2));
    expect(capitaleSostenibile(200000, 0, 10), 600000);
    expect(capitaleSostenibile(0, 3, 240), 0);
  });

  test('giorno dopo N mesi: si ferma all\'ultimo giorno dei mesi corti, anche indietro', () {
    expect(giornoDopoMesi(DateTime(2027, 1, 31), 1), DateTime(2027, 2, 28));
    expect(giornoDopoMesi(DateTime(2027, 3, 30), -1), DateTime(2027, 2, 28));
    expect(giornoDopoMesi(DateTime(2026, 12, 15), 1), DateTime(2027, 1, 15));
    expect(giornoDopoMesi(DateTime(2027, 5, 31), -3), DateTime(2027, 2, 28));
  });
}
