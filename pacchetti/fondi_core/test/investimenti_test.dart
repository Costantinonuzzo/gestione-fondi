import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final oggi = DateTime(2026, 12, 10);
  final etf = Posizione(
    id: 'a',
    nome: 'ETF Mondo',
    tipo: TipoStrumento.etf,
    codice: 'IE00B4L5Y983',
    quantita: 50,
    prezzoCaricoCent: 8000, // 4.000 € investiti
    prezzoCent: 10000, // valgono 5.000 €
    dataPrezzo: DateTime(2026, 12, 9),
    dataAcquisto: DateTime(2024, 12, 10), // due anni fa
  );
  final btp = Posizione(
    id: 'b',
    nome: 'BTP 2030',
    tipo: TipoStrumento.titoloStato,
    quantita: 2000, // valore nominale: prezzo per 1 € nominale in centesimi
    prezzoCaricoCent: 98,
    prezzoCent: 101,
    dataPrezzo: DateTime(2026, 10, 1),
    cedoleCent: 6000,
  );
  final cripto = Posizione(
    id: 'c',
    nome: 'Bitcoin',
    tipo: TipoStrumento.cripto,
    quantita: 0.02,
    prezzoCaricoCent: 9000000,
    prezzoCent: 8000000,
    dataPrezzo: oggi,
  );

  test('una posizione: investito, valore, guadagno, imposta per tipo e rendimento annuo', () {
    expect(etf.investitoCent, 400000);
    expect(etf.valoreCent, 500000);
    expect(etf.guadagnoCent, 100000);
    expect(etf.rendimento, 25);
    expect(etf.impostaStimataCent, 26000); // 26% su 1.000 €
    expect(etf.nettoCent, 474000);
    // 25% in due anni: circa 11,8% l'anno
    expect(etf.rendimentoAnnuo(oggi), closeTo(11.8, 0.1));
    expect(etf.prezzoVecchio(oggi), isFalse);

    expect(btp.investitoCent, 196000);
    expect(btp.valoreCent, 202000);
    expect(btp.guadagnoCent, 6000);
    expect(btp.guadagnoTotaleCent, 12000); // con le cedole
    expect(btp.impostaStimataCent, 750); // 12,5% su 60 €
    expect(btp.rendimentoAnnuo(oggi), isNull); // senza data di acquisto
    expect(btp.prezzoVecchio(oggi), isTrue); // prezzo di piu' di 30 giorni fa

    expect(cripto.investitoCent, 180000);
    expect(cripto.valoreCent, 160000);
    expect(cripto.guadagnoCent, -20000);
    expect(cripto.impostaStimataCent, 0); // in perdita niente imposta
    expect(cripto.rendimento, closeTo(-11.11, 0.01));
  });

  test('comprare altre unita\' aggiorna il prezzo medio; vendere calcola plusvalenza e imposta', () {
    // 50 a 80 € + 50 a 100 € = 100 a 90 €
    expect(prezzoMedioDopoAcquisto(50, 8000, 50, 10000), 9000);
    final dopo = etf.dopoAcquisto(50, 10000, giorno: oggi);
    expect(dopo.quantita, 100);
    expect(dopo.prezzoCaricoCent, 9000);
    expect(dopo.prezzoCent, 10000);
    expect(dopo.dataPrezzo, oggi);
    expect(dopo.dataAcquisto, DateTime(2024, 12, 10)); // resta il primo acquisto
    expect(() => etf.dopoAcquisto(0, 10000), throwsArgumentError);

    // vendo 20 a 110 €: ricavo 2.200, costo 1.600, plusvalenza 600, imposta 156
    final v = etf.vendita(20, 11000, giorno: oggi);
    expect(v.ricavoCent, 220000);
    expect(v.costoCent, 160000);
    expect(v.plusvalenzaCent, 60000);
    expect(v.impostaCent, 15600);
    expect(v.nettoCent, 204400);
    expect(v.residua!.quantita, 30);
    expect(v.residua!.prezzoCaricoCent, 8000); // il carico medio non cambia
    expect(v.residua!.prezzoCent, 11000);
    // vendo tutto in perdita: niente imposta, posizione chiusa
    final tutta = cripto.vendita(0.02, 7000000);
    expect(tutta.plusvalenzaCent, -40000);
    expect(tutta.impostaCent, 0);
    expect(tutta.residua, isNull);
    expect(() => etf.vendita(51, 10000), throwsArgumentError);
  });

  test('portafoglio: totali, imposte senza compensare, bollo, pesi, tipi, prezzi vecchi, patrimonio', () {
    final p = Portafoglio([btp, cripto, etf], oggi: oggi);
    expect(p.posizioni.map((x) => x.id), ['a', 'b', 'c']); // dal valore piu' grande
    expect(p.investitoCent, 776000);
    expect(p.valoreCent, 862000);
    expect(p.guadagnoCent, 86000);
    expect(p.cedoleCent, 6000);
    expect(p.guadagnoTotaleCent, 92000);
    expect(p.rendimento, closeTo(11.86, 0.01));
    expect(p.impostaStimataCent, 26750); // la perdita sulle cripto non compensa
    expect(p.nettoCent, 835250);
    expect(p.bolloAnnuoCent, 1724); // 0,20% di 8.620 €
    expect(p.rendimentoAnnuo, closeTo(11.8, 0.1)); // solo l'ETF ha la data
    expect(p.pesi[0], closeTo(58.0, 0.1));
    expect(p.piuGrande!.$1.id, 'a');
    expect(p.concentrato, isTrue); // l'ETF e' il 58%
    final tipi = p.perTipo();
    expect(tipi.map((t) => t.tipo), [TipoStrumento.etf, TipoStrumento.titoloStato, TipoStrumento.cripto]);
    expect(tipi[1].quota, closeTo(23.4, 0.1));
    expect(p.prezziVecchi.map((x) => x.id), ['b']);
    expect(p.prezziAggiornatiAl, DateTime(2026, 10, 1));
    expect(p.pesoSulPatrimonio(2000000), closeTo(43.1, 0.1));
    expect(p.pesoSulPatrimonio(0), isNull);

    final vuoto = Portafoglio(const [], oggi: oggi);
    expect(vuoto.vuoto, isTrue);
    expect(vuoto.rendimento, isNull);
    expect(vuoto.piuGrande, isNull);
    expect(vuoto.concentrato, isFalse);
    expect(Portafoglio([etf], oggi: oggi).concentrato, isFalse); // una sola posizione non e' concentrazione
  });

  test('le posizioni vanno e tornano dal JSON', () {
    final p = Portafoglio([etf, btp, cripto], oggi: oggi);
    final letto = Portafoglio.daJson(p.comeJson());
    expect(letto.length, 3);
    final e = letto.singleWhere((x) => x.id == 'a');
    expect(e.nome, 'ETF Mondo');
    expect(e.tipo, TipoStrumento.etf);
    expect(e.codice, 'IE00B4L5Y983');
    expect(e.quantita, 50);
    expect(e.prezzoCaricoCent, 8000);
    expect(e.dataPrezzo, DateTime(2026, 12, 9));
    expect(e.dataAcquisto, DateTime(2024, 12, 10));
    final b = letto.singleWhere((x) => x.id == 'b');
    expect(b.cedoleCent, 6000);
    expect(b.codice, isNull);
    expect(b.dataAcquisto, isNull);
    expect(letto.singleWhere((x) => x.id == 'c').tipo, TipoStrumento.cripto);
    // tipo sconosciuto o voce rotta: "altro" e saltata
    expect(Posizione.daMappa({...etf.comeMappa(), 'tipo': 'boh'})!.tipo, TipoStrumento.altro);
    expect(
        Portafoglio.daJson([
          1,
          'x',
          {'id': 'z'}
        ]),
        isEmpty);
    expect(Portafoglio.daJson(null), isEmpty);
  });
}
