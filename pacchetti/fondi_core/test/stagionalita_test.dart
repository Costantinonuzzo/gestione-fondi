import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

/// Due anni: 1.000 € al mese, dicembre 1.500 (500 di regali), agosto 1.300, febbraio 800.
Map<String, int> _dueAnni() => {
      for (final anno in [2024, 2025])
        for (var m = 1; m <= 12; m++)
          '$anno-${m.toString().padLeft(2, '0')}': switch (m) {
            12 => 150000,
            8 => 130000,
            2 => 80000,
            _ => 100000,
          },
    };

Map<String, Map<String, int>> _categorie() => {
      for (final anno in [2024, 2025])
        for (var m = 1; m <= 12; m++)
          '$anno-${m.toString().padLeft(2, '0')}': {
            'cibo': 40000,
            if (m == 12) 'regali': 50000,
            if (m == 8) 'viaggi': 30000,
          },
    };

void main() {
  test('con meno di 12 mesi non si dice nulla, i mesi senza spese non contano', () {
    expect(
        calcolaStagionalita(
            uscitePerMese: {for (var m = 1; m <= 11; m++) '2025-${m.toString().padLeft(2, '0')}': 1000}),
        isNull);
    final conVuoti = {
      for (var m = 1; m <= 12; m++) '2025-${m.toString().padLeft(2, '0')}': m == 6 ? 0 : 1000
    };
    expect(calcolaStagionalita(uscitePerMese: conVuoti), isNull);
    expect(calcolaStagionalita(uscitePerMese: conVuoti, minimoMesi: 11), isNotNull);
    expect(calcolaStagionalita(uscitePerMese: {'boh': 1000, '2025-13': 1000}, minimoMesi: 1), isNull);
  });

  test('media per mese dell\'anno, mesi cari e leggeri, categorie che spiegano lo scarto', () {
    final s = calcolaStagionalita(uscitePerMese: _dueAnni(), categoriePerMese: _categorie())!;
    expect(s.mesiOsservati, 24);
    expect(s.affidabile, isTrue);
    expect(s.mediaMensileCent, 105000); // (24.000 + 1.000 + 600 - 400) / 24
    expect(s.mesi.map((m) => m.mese), List.generate(12, (i) => i + 1));
    final dicembre = s.perMese(12);
    expect(dicembre.nome, 'dicembre');
    expect(dicembre.mediaCent, 150000);
    expect(dicembre.osservazioni, 2);
    expect(dicembre.extraCent, 45000);
    expect(dicembre.indice, closeTo(1.4286, 0.001));
    expect(dicembre.caro, isTrue);
    expect(dicembre.categorie.map((c) => c.id), ['regali']); // il cibo e' uguale tutto l'anno
    expect(dicembre.categorie.single.extraCent, 45833); // 500 contro 41,67 di media
    expect(s.perMese(2).leggero, isTrue);
    expect(s.perMese(5).caro, isFalse);
    expect(s.perMese(5).leggero, isFalse);
    expect(s.cari.map((m) => m.mese), [12, 8]);
    expect(s.leggeri.map((m) => m.mese), [2]);
  });

  test('fattore per la previsione: dicembre dopo tre mesi normali vale circa 1,5', () {
    final s = calcolaStagionalita(uscitePerMese: _dueAnni())!;
    // indice di dicembre 1,4286 / indice medio di settembre-novembre 0,952
    expect(s.fattorePrevisione(12), closeTo(1.5, 0.01));
    expect(
        s.fattorePrevisione(1), closeTo((100000 / 105000) / ((100000 + 100000 + 150000) / 3 / 105000), 0.01));
    expect(s.fattorePrevisione(6), closeTo(1, 0.001)); // marzo-maggio normali prima di un giugno normale
    expect(s.fattorePrevisione(5), greaterThan(1)); // febbraio leggero abbassa la media recente
    expect(s.fattorePrevisione(2), lessThan(1));
  });

  test('mesi mai visti: media generale, nessun avviso, fattore 1', () {
    // tredici mesi: gennaio 2025 - gennaio 2026, senza mai febbraio... e con un dicembre caro
    final uscite = {
      for (var i = 0; i < 13; i++)
        if (DateTime(2025, 1 + i) case final d)
          '${d.year}-${d.month.toString().padLeft(2, '0')}': d.month == 12 ? 200000 : 100000,
    };
    final s = calcolaStagionalita(uscitePerMese: uscite)!;
    expect(s.mesiOsservati, 13);
    expect(s.affidabile, isFalse);
    expect(s.perMese(1).osservazioni, 2);
    expect(s.perMese(12).caro, isTrue);
    final senzaDati = calcolaStagionalita(uscitePerMese: {
      for (final e in uscite.entries)
        if (!e.key.endsWith('-03')) e.key: e.value
    }, minimoMesi: 12)!;
    expect(senzaDati.perMese(3).osservazioni, 0);
    expect(senzaDati.perMese(3).mediaCent, senzaDati.mediaMensileCent);
    expect(senzaDati.perMese(3).caro, isFalse);
    expect(senzaDati.fattorePrevisione(3), 1);
  });
}
