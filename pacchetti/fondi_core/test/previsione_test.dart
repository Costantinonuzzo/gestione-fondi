import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final oggi = DateTime(2026, 12, 8, 15);
  final fine = DateTime(2026, 12, 31);

  test('scadenze da pagare, entrate attese, spese variabili e punto piu\' basso', () {
    final p = Previsione.calcola(
      oggi: oggi,
      al: fine,
      saldoOggiCent: 50000,
      spesaGiornalieraCent: -1000,
      scadenze: [
        // affitto il 10: da pagare
        ScadenzaPrevista(
          id: 'affitto',
          nome: 'Affitto',
          importoCent: -70000,
          frequenza: Frequenza.mensile,
          inizio: DateTime(2026, 1, 10),
          pagamenti: [DateTime(2026, 11, 10)],
        ),
        // stipendio il 27
        ScadenzaPrevista(
          id: 'stipendio',
          nome: 'Stipendio',
          importoCent: 180000,
          frequenza: Frequenza.mensile,
          inizio: DateTime(2026, 1, 27),
          pagamenti: [DateTime(2026, 11, 27)],
        ),
        // Netflix il 5: gia' pagato
        ScadenzaPrevista(
          id: 'netflix',
          nome: 'Netflix',
          importoCent: -1299,
          frequenza: Frequenza.mensile,
          inizio: DateTime(2026, 1, 5),
          pagamenti: [DateTime(2026, 12, 5)],
        ),
        // luce il 3: non ancora pagata, in ritardo
        ScadenzaPrevista(
          id: 'luce',
          nome: 'Luce',
          importoCent: -8000,
          frequenza: Frequenza.mensile,
          inizio: DateTime(2026, 1, 3),
          pagamenti: [DateTime(2026, 11, 3)],
        ),
        // bollo a marzo: fuori dal periodo
        ScadenzaPrevista(
          id: 'bollo',
          nome: 'Bollo',
          importoCent: -25000,
          frequenza: Frequenza.annuale,
          inizio: DateTime(2025, 3, 15),
        ),
      ],
    );
    expect(p.voci.map((v) => (v.nome, v.data.day, v.inRitardo)), [
      ('Luce', 8, true),
      ('Affitto', 10, false),
      ('Stipendio', 27, false),
    ]);
    expect(p.giorniRimanenti, 23);
    expect(p.usciteFisseCent, -78000);
    expect(p.entrateFisseCent, 180000);
    expect(p.speseVariabiliCent, -23000);
    expect(p.saldoFinaleCent, 50000 - 78000 + 180000 - 23000);
    // l'8 la luce, il 10 l'affitto: fino al 26 si scende
    expect(p.andamento.first, 42000);
    expect(p.minimo.giorno, DateTime(2026, 12, 26));
    expect(p.minimo.saldoCent, 42000 - 70000 - 18 * 1000);
    // ma in rosso ci va gia' il 10, con l'affitto: prima del punto piu' basso
    expect(p.primoSottoZero, DateTime(2026, 12, 10));
    expect(p.giorni.last, DateTime(2026, 12, 31));
  });

  test('pagamento in anticipo e scadenza terminata', () {
    final p = Previsione.calcola(
      oggi: oggi,
      al: fine,
      saldoOggiCent: 0,
      scadenze: [
        ScadenzaPrevista(
          id: 'a',
          nome: 'Palestra',
          importoCent: -4000,
          frequenza: Frequenza.mensile,
          inizio: DateTime(2026, 1, 15),
          pagamenti: [DateTime(2026, 12, 7)], // pagata in anticipo
        ),
        ScadenzaPrevista(
          id: 'b',
          nome: 'Rata',
          importoCent: -10000,
          frequenza: Frequenza.mensile,
          inizio: DateTime(2026, 1, 20),
          fine: DateTime(2026, 11, 30),
        ),
      ],
    );
    expect(p.voci, isEmpty);
    expect(p.saldoFinaleCent, 0);
    expect(p.speseVariabiliCent, 0);
  });

  test('spesa variabile media', () {
    final movimenti = {
      DateTime(2026, 12, 1): -3000,
      DateTime(2026, 11, 20): -2000,
      DateTime(2026, 12, 8): -9999, // oggi: non conta
      DateTime(2026, 8, 1): -50000, // oltre 90 giorni
    };
    expect(spesaGiornalieraMedia(movimenti: movimenti, oggi: oggi), (-5000 / 90).round());
    // pochi dati: si divide solo per i giorni coperti
    expect(
      spesaGiornalieraMedia(movimenti: movimenti, oggi: oggi, primoGiorno: DateTime(2026, 11, 18)),
      (-5000 / 20).round(),
    );
    expect(
        spesaGiornalieraMedia(movimenti: movimenti, oggi: oggi, primoGiorno: DateTime(2026, 12, 1)), isNull);
    // rimborsi oltre le spese: mai positiva
    expect(spesaGiornalieraMedia(movimenti: {DateTime(2026, 12, 1): 5000}, oggi: oggi), 0);
  });

  test('spese una tantum: pesano come una spesa grande normale', () {
    // 30 spese da 10-40 euro e un televisore da 1.500 euro
    final movimenti = [
      for (var i = 0; i < 30; i++) (DateTime(2026, 11, 1 + i % 28), -(1000 + (i % 4) * 1000)),
      (DateTime(2026, 11, 15), -150000),
      (DateTime(2026, 11, 16), 2000), // rimborso: resta com'e'
    ];
    final perGiorno = speseVariabiliPerGiorno(movimenti);
    // 90° percentile 40 € -> soglia 3 * 40 = 120 €, ma almeno 100 €: 120 €
    final totale = perGiorno.values.fold<int>(0, (t, v) => t + v);
    final senzaTv = movimenti.where((m) => m.$2 > -150000).fold<int>(0, (t, m) => t + m.$2);
    expect(totale, senzaTv - 12000);
    // poche spese: nulla da ridimensionare
    expect(speseVariabiliPerGiorno([(DateTime(2026, 11, 1), -150000)]), {DateTime(2026, 11, 1): -150000});
  });

  test('bollette col prezzo che cambia: stessa stagione dell\'anno prima o ultimi 3 pagamenti', () {
    final gas = [
      (DateTime(2025, 12, 20), -18000),
      (DateTime(2026, 2, 20), -16000),
      (DateTime(2026, 6, 20), -3000),
      (DateTime(2026, 8, 20), -2500),
      (DateTime(2026, 10, 20), -6000),
    ];
    // dicembre: come lo scorso dicembre
    expect(importoStimatoScadenza(importoCent: -5000, pagati: gas, data: DateTime(2026, 12, 20)), -18000);
    // senza lo stesso periodo dell'anno prima: media degli ultimi 3
    final recenti = gas.sublist(2);
    expect(
      importoStimatoScadenza(importoCent: -5000, pagati: recenti, data: DateTime(2026, 12, 20)),
      ((-3000 - 2500 - 6000) / 3).round(),
    );
    // nessun pagamento: l'importo inserito
    expect(importoStimatoScadenza(importoCent: -5000, pagati: const [], data: DateTime(2026, 12, 20)), -5000);

    final p = Previsione.calcola(
      oggi: DateTime(2026, 12, 8),
      al: DateTime(2026, 12, 31),
      saldoOggiCent: 100000,
      scadenze: [
        ScadenzaPrevista(
          id: 'gas',
          nome: 'Gas',
          importoCent: -5000,
          frequenza: Frequenza(UnitaFrequenza.mese, intervallo: 2),
          inizio: DateTime(2025, 12, 20),
          pagamenti: [for (final (d, _) in gas) d],
          stimato: true,
          importiPagati: gas,
        ),
      ],
    );
    expect(p.voci.single.importoCent, -18000);
    expect(p.saldoFinaleCent, 82000);
  });
}
