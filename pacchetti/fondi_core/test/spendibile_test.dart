import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final oggi = DateTime(2026, 12, 10, 9);
  final fine = DateTime(2026, 12, 31);

  ScadenzaPrevista scadenza(String nome, int cent, int giorno, {bool pagata = false}) => ScadenzaPrevista(
        id: nome,
        nome: nome,
        importoCent: cent,
        frequenza: Frequenza.mensile,
        inizio: DateTime(2026, 1, giorno),
        pagamenti: [DateTime(2026, 11, giorno), if (pagata) DateTime(2026, 12, giorno)],
      );

  test('fino al prossimo stipendio: saldo meno scadenze e piano, diviso per i giorni', () {
    final p = Previsione.calcola(
      oggi: oggi,
      al: fine,
      saldoOggiCent: 120000,
      spesaGiornalieraCent: -2500,
      scadenze: [
        scadenza('Affitto', -65000, 15),
        scadenza('Netflix', -1299, 5, pagata: true), // gia' pagata: non conta
        scadenza('Stipendio', 200000, 27),
        scadenza('Palestra', -4000, 28), // dopo lo stipendio: fuori
      ],
    );
    final s = calcolaSpendibile(previsione: p, pianoMancanteCent: 20000);
    expect(s.alProssimoStipendio, isTrue);
    expect(s.fino, DateTime(2026, 12, 26));
    expect(s.giorni, 17);
    expect(s.voci.map((v) => v.nome), ['Affitto']);
    expect(s.speseFisseCent, -65000);
    expect(s.entrateFisseCent, 0);
    expect(s.pianoCent, 20000);
    expect(s.spendibileCent, 120000 - 65000 - 20000);
    expect(s.alGiornoCent, 35000 ~/ 17);
    expect(s.inRosso, isFalse);
    // 20,58 € al giorno contro i 25 € che si spendono di solito
    expect(s.rispettoAlSolito, closeTo(2058 / 2500, 0.001));
  });

  test('senza stipendio in arrivo si va a fine mese; in rosso se il saldo non copre le scadenze', () {
    final p = Previsione.calcola(
      oggi: oggi,
      al: fine,
      saldoOggiCent: 30000,
      scadenze: [scadenza('Affitto', -65000, 15), scadenza('Rimborso', 10000, 20)],
    );
    final s = calcolaSpendibile(previsione: p, pianoMancanteCent: -5);
    // il rimborso del 20 e' un'entrata fissa, ma non e' "lo stipendio" che chiude il periodo?
    // Lo e': e' la prima entrata fissa dopo oggi. Fino al 19, 10 giorni.
    expect(s.alProssimoStipendio, isTrue);
    expect(s.fino, DateTime(2026, 12, 19));
    expect(s.giorni, 10);
    expect(s.pianoCent, 0);
    expect(s.spendibileCent, 30000 - 65000);
    expect(s.inRosso, isTrue);
    expect(s.soloConIlPiano, isFalse);
    expect(s.alGiornoCent, 0);
    expect(s.rispettoAlSolito, isNull);

    final senza = calcolaSpendibile(
      previsione: Previsione.calcola(oggi: oggi, al: fine, saldoOggiCent: 50000, scadenze: const []),
      pianoMancanteCent: 60000,
    );
    expect(senza.alProssimoStipendio, isFalse);
    expect(senza.fino, fine);
    expect(senza.giorni, 22);
    expect(senza.inRosso, isTrue);
    // le scadenze sono coperte: e' il piano che non ci sta tutto
    expect(senza.soloConIlPiano, isTrue);
  });

  test('previsione con fascia: cresce con la radice dei giorni e non supera il "senza spese variabili"', () {
    final p = Previsione.calcola(
      oggi: oggi,
      al: DateTime(2026, 12, 14),
      saldoOggiCent: 100000,
      spesaGiornalieraCent: -1000,
      scartoGiornalieroCent: 3000,
      scadenze: const [],
    );
    expect(p.conFascia, isTrue);
    expect(p.andamento, [100000, 99000, 98000, 97000, 96000]);
    // dopo 4 giorni: 3000 x 2 = 6000 di scarto
    expect(p.andamentoBasso.last, 96000 - 6000);
    expect(p.saldoFinaleBassoCent, 90000);
    // in alto al massimo come senza spese variabili (100000), non 102000
    expect(p.andamentoAlto, [100000, 100000, 100000, 100000, 100000]);
    expect(p.saldoFinaleAltoCent, 100000);
    // senza stima della spesa media niente fascia
    final s = Previsione.calcola(
      oggi: oggi,
      al: DateTime(2026, 12, 14),
      saldoOggiCent: 100000,
      scartoGiornalieroCent: 3000,
      scadenze: const [],
    );
    expect(s.conFascia, isFalse);
    expect(s.andamentoBasso, s.andamento);
  });

  test('deviazione giornaliera sulle stesse giornate della media', () {
    // 20 giorni di dati: 10 giorni da 20 € e 10 senza spese -> media 10 €, deviazione ~10,26 €
    final movimenti = {for (var g = 1; g <= 20; g += 2) DateTime(2026, 11, 20 + g): -2000};
    final primo = DateTime(2026, 11, 21);
    final media = spesaGiornalieraMedia(movimenti: movimenti, oggi: oggi, primoGiorno: primo);
    final dev = deviazioneGiornaliera(movimenti: movimenti, oggi: oggi, primoGiorno: primo);
    // dal 21 novembre al 9 dicembre: 19 giorni coperti
    expect(media, isNotNull);
    expect(dev, isNotNull);
    expect(dev!, greaterThan(media!.abs() ~/ 2));
    expect(dev, lessThan(2000));
    expect(
        deviazioneGiornaliera(movimenti: movimenti, oggi: oggi, primoGiorno: DateTime(2026, 12, 1)), isNull);
  });
}
