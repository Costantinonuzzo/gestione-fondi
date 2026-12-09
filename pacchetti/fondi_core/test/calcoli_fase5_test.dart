import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final oggi = DateTime(2026, 12, 9);

  MeseConsigli mese(int m, {int entrate = 200000, int uscite = 150000, int ess = 60000, int imp = 30000}) =>
      MeseConsigli(
        mese: DateTime(2026, m),
        entrateCent: entrate,
        usciteCent: uscite,
        essenzialiCent: ess,
        importantiCent: imp,
      );

  test('regola 50/30/20 e autonomia senza entrate', () {
    final s = calcolaSalute(
      DatiConsigli(
        oggi: oggi,
        mesi: [for (var m = 6; m <= 11; m++) mese(m)],
        saldoCorrentiCent: 300000,
        saldoRisparmiCent: 150000,
      ),
    );
    final r = s.regola!;
    expect(r.entrateCent, 200000);
    expect(r.necessitaCent, 90000); // essenziali + importanti
    expect(r.desideriCent, 60000);
    expect(r.risparmioCent, 50000);
    expect(r.quotaNecessita, closeTo(0.45, 0.001));
    expect(r.quotaDesideri, closeTo(0.30, 0.001));
    expect(r.quotaRisparmio, closeTo(0.25, 0.001));
    expect(r.rispettata, isTrue);

    final a = s.autonomia!;
    expect(a.mesi, closeTo(3.0, 0.001)); // 4.500 € / 1.500 € al mese
    expect(a.mesiSoloNecessita, closeTo(5.0, 0.001)); // 4.500 € / 900 €
    expect(a.finoAl, DateTime(2026, 12, 9 + 91));
    expect(a.finoAlSoloNecessita!.isAfter(a.finoAl!), isTrue);

    // troppi desideri: il consiglio dice quanto tagliare
    final spendaccione = calcolaSalute(
      DatiConsigli(oggi: oggi, mesi: [for (var m = 9; m <= 11; m++) mese(m, uscite: 190000)]),
    ).regola!;
    expect(spendaccione.rispettata, isFalse);
    expect(spendaccione.quotaDesideri, closeTo(0.5, 0.001));
    expect(spendaccione.consiglio, contains(formattaEuro(40000)));
    // senza categorie classificate tutto finisce nei desideri
    final senza = calcolaSalute(
      DatiConsigli(oggi: oggi, mesi: [mese(11, ess: 0, imp: 0)]),
    ).regola!;
    expect(senza.nonClassificateCent, 150000);
    expect(senza.necessitaCent, 0);
  });

  test('obiettivo: data prevista al ritmo degli ultimi mesi', () {
    final a = AndamentoObiettivo(
      obiettivoCent: 300000,
      versatoCent: 100000,
      oggi: oggi,
      scadenza: DateTime(2027, 6, 30),
      ritmoMensileCent: 40000,
    );
    expect(a.dataPrevista, DateTime(2027, 5)); // 2.000 € mancanti a 400 € al mese: 5 mesi
    expect(a.mesiOltreScadenza, -1);
    final lento = AndamentoObiettivo(
      obiettivoCent: 300000,
      versatoCent: 100000,
      oggi: oggi,
      scadenza: DateTime(2027, 6, 30),
      ritmoMensileCent: 10000,
    );
    expect(lento.dataPrevista, DateTime(2028, 8));
    expect(lento.mesiOltreScadenza, 14);
    expect(
      AndamentoObiettivo(obiettivoCent: 300000, versatoCent: 100000, oggi: oggi, ritmoMensileCent: 0)
          .dataPrevista,
      isNull,
    );
    expect(ritmoMensile(variazioneCent: 90000, giorni: 90), 30440);
    expect(ritmoMensile(variazioneCent: 90000, giorni: 10), isNull);
  });

  test('spese insolite nello stesso negozio', () {
    var n = 0;
    SpesaConsigli spesa(DateTime d, int cent, [String testo = 'ESSELUNGA 1234 MILANO']) =>
        SpesaConsigli(id: 's${n++}', data: d, descrizione: testo, importoCent: cent);
    final spese = [
      for (var i = 0; i < 6; i++) spesa(DateTime(2026, 9, 1 + i * 10), 4000 + i * 200),
      spesa(DateTime(2026, 12, 3), 18240, 'ESSELUNGA 99 ROMA'),
      spesa(DateTime(2026, 12, 4), 5000), // normale
      for (var i = 0; i < 5; i++) spesa(DateTime(2026, 10, 1 + i), 300, 'BAR CENTRALE'),
      spesa(DateTime(2026, 12, 5), 1500, 'BAR CENTRALE'), // 5 volte, ma solo 12 € in piu'
      spesa(DateTime(2026, 8, 1), 90000, 'NEGOZIO ESEMPIO'), // una sola: niente confronto
    ];
    final anomale = trovaSpeseAnomale(spese, oggi: oggi);
    expect(anomale, hasLength(1));
    expect(anomale.single.spesa.importoCent, 18240);
    expect(anomale.single.solitoCent, 4600);
    expect(testoNegozio('ESSELUNGA 1234 MILANO'), 'esselunga');
    expect(testoNegozio('BAR CENTRALE 12'), 'bar centrale');

    final consigli = generaConsigli(DatiConsigli(oggi: oggi, mesi: const [], spese: spese));
    final c = consigli.singleWhere((c) => c.tipo == 'spesa_anomala');
    expect(c.titolo, contains('182,40'));
    expect(c.testo, contains('46,00'));
  });

  test('patrimonio tra 12 mesi al ritmo degli ultimi 6', () {
    final giorni = elencoGiorni(DateTime(2026, 6, 1), oggi);
    // +10 € al giorno, con lo stipendio che fa salire e scendere il saldo nel mese
    final totale = [
      for (var i = 0; i < giorni.length; i++) 1000000 + i * 1000 + (giorni[i].day < 15 ? 50000 : -50000),
    ];
    final p = proiettaPatrimonio(giorni: giorni, totale: totale, oggi: oggi)!;
    expect(p.alMeseCent, closeTo(30440, 3000));
    expect(p.oggiCent, totale.last);
    expect(p.punti.map((x) => x.$1), [DateTime(2027, 3, 9), DateTime(2027, 6, 9), DateTime(2027, 12, 9)]);
    expect(p.tra12MesiCent, closeTo(totale.last + 365 * 1000, 40000));
    // pochi giorni: nessuna stima
    expect(
      proiettaPatrimonio(
          giorni: giorni.sublist(giorni.length - 30), totale: totale.sublist(totale.length - 30), oggi: oggi),
      isNull,
    );
  });
}
