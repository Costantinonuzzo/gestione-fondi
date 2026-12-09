import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('giacenza media e saldo al 31 dicembre di un anno intero', () {
    // 2025: 1.000 € fino al 30 giugno, poi 7.000 € fino a fine anno
    final giorni = elencoGiorni(DateTime(2024, 12, 1), DateTime(2026, 1, 10));
    final saldi = [
      for (final g in giorni) g.year == 2025 && g.month >= 7 ? 700000 : (g.year == 2026 ? 0 : 100000),
    ];
    final g = giacenzaAnno(anno: 2025, giorni: giorni, saldi: saldi, oggi: DateTime(2026, 3, 1));
    expect(g.giorniPeriodo, 365);
    expect(g.giorniNoti, 365);
    expect(g.completa, isTrue);
    expect(g.saldoFineCent, 700000);
    expect(g.giacenzaMediaCent, ((181 * 100000 + 184 * 700000) / 365).round());
    expect(bolloContiCorrenti(g.giacenzaMediaCent), 0); // 4.024 € di media: sotto i 5.000
    expect(bolloContiCorrenti(500001), 3420);
    expect(bolloContiCorrenti(500000), 0);
    expect(annoGiacenzePerIsee(2027), 2025);
  });

  test('giacenza con il conto aggiunto a meta\' anno e anno in corso', () {
    final giorni = elencoGiorni(DateTime(2026, 1, 1), DateTime(2026, 12, 31));
    final saldi = [for (final g in giorni) g.month < 3 ? null : 200000];
    final g = giacenzaAnno(anno: 2026, giorni: giorni, saldi: saldi, oggi: DateTime(2026, 3, 31));
    expect(g.giorniPeriodo, 90);
    expect(g.giorniNoti, 31);
    expect(g.datiDal, DateTime(2026, 3, 1));
    expect(g.fino, DateTime(2026, 3, 31));
    expect(g.completa, isFalse);
    expect(g.giacenzaMediaCent, 200000);
    // anno passato senza dati
    final vuoto = giacenzaAnno(anno: 2024, giorni: giorni, saldi: saldi, oggi: DateTime(2026, 3, 31));
    expect(vuoto.giorniNoti, 0);
    expect(vuoto.saldoFineCent, isNull);
  });

  test('interessi del conto deposito: ritenuta 26% e bollo 0,20%', () {
    final i = InteressiAnno(saldoCent: 1000000, tassoLordo: 2.5);
    expect(i.lordiCent, 25000); // 250 € lordi su 10.000 €
    expect(i.ritenutaCent, 6500);
    expect(i.nettiCent, 18500);
    expect(i.bolloCent, 2000);
    expect(i.guadagnoCent, 16500);
    expect(i.alMeseCent, 1375);
    expect(i.rendimentoNetto, closeTo(1.65, 0.0001));
    expect(InteressiAnno(saldoCent: 1000000, tassoLordo: 2.5, conBollo: false).guadagnoCent, 18500);
    expect(bolloDeposito(-100), 0);
    // 30 € di interessi in 90 giorni su 6.000 € di media: circa il 2% l'anno
    expect(tassoEffettivo(interessiCent: 3000, giacenzaMediaCent: 600000, giorni: 90), closeTo(2.03, 0.01));
    expect(tassoEffettivo(interessiCent: 0, giacenzaMediaCent: 600000, giorni: 90), isNull);
  });
}
