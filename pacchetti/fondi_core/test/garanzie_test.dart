import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

Garanzia _g(String id, DateTime acquisto, {DateTime? scadenza, String? negozio, String? tx}) => Garanzia(
      id: id,
      spaceId: 's',
      prodotto: 'Lavatrice',
      dataAcquisto: acquisto,
      scadenza: scadenza ?? scadenzaGaranzia(acquisto),
      negozio: negozio,
      transactionId: tx,
    );

void main() {
  test('scadenza a 24 mesi, anche a fine mese', () {
    expect(scadenzaGaranzia(DateTime(2025, 3, 15)), DateTime(2027, 3, 15));
    expect(scadenzaGaranzia(DateTime(2026, 1, 31), mesi: 1), DateTime(2026, 2, 28));
    expect(scadenzaGaranzia(DateTime(2024, 2, 29), mesi: 12), DateTime(2025, 2, 28));
    expect(scadenzaGaranzia(DateTime(2026, 12, 8), mesi: -24), DateTime(2024, 12, 8));
  });

  test('categorie durevoli', () {
    expect(eDurevole('spesa.casa.arredamento.elettrodomestici'), isTrue);
    expect(eDurevole('spesa.tecnologia.dispositivi.smartphone'), isTrue);
    expect(eDurevole('spesa.tecnologia.dispositivi'), isTrue);
    expect(eDurevole('spesa.tecnologia.dispositivi.riparazioni'), isFalse);
    expect(eDurevole('spesa.alimentari.spesa.supermercato'), isFalse);
    expect(eDurevole(null), isFalse);
  });

  test('stato e avvisi', () {
    final oggi = DateTime(2026, 12, 8);
    final valida = _g('a', DateTime(2026, 1, 10));
    final quasi = _g('b', DateTime(2024, 12, 20), negozio: 'Negozio Esempio', tx: 't');
    final scaduta = _g('c', DateTime(2024, 11, 1));
    expect(valida.stato(oggi), StatoGaranzia.valida);
    expect(quasi.stato(oggi), StatoGaranzia.inScadenza);
    expect(scaduta.stato(oggi), StatoGaranzia.scaduta);
    expect(quasi.giorniAllaScadenza(oggi), 12);

    final avvisi = avvisiGaranzie([valida, quasi, scaduta], oggi: oggi);
    expect(avvisi, hasLength(1));
    expect(avvisi.single.chiave, 'garanzia:b:2026-12-20');
    expect(avvisi.single.titolo, 'La garanzia di Lavatrice scade il 20/12/2026');
    expect(avvisi.single.testo, contains('Negozio Esempio'));
    expect(avvisi.single.testo, contains('scontrino'));

    final s = situazioneGaranzie([valida, quasi, scaduta], oggi: oggi);
    expect(s.valide, 1);
    expect(s.inScadenza, 1);
    expect(s.prossima?.id, 'b');
  });

  test('proposte: solo recenti, sopra il minimo, non coperte, prima con scontrino', () {
    final oggi = DateTime(2026, 12, 8);
    AcquistoDurevole a(String id, DateTime d, int cent, {bool sc = false}) => AcquistoDurevole(
          transactionId: id,
          spaceId: 's',
          descrizione: id,
          data: d,
          importoCent: cent,
          conScontrino: sc,
        );
    final r = acquistiDaProporre(
      [
        a('vecchio', DateTime(2024, 11, 1), 50000),
        a('piccolo', DateTime(2026, 11, 1), 1500),
        a('coperto', DateTime(2026, 11, 1), 50000),
        a('scartato', DateTime(2026, 11, 1), 50000),
        a('recente', DateTime(2026, 12, 1), 40000),
        a('scontrino', DateTime(2026, 6, 1), 40000, sc: true),
      ],
      giaCoperti: {'coperto'},
      scartati: {'scartato'},
      oggi: oggi,
    );
    expect([for (final x in r) x.transactionId], ['scontrino', 'recente']);
  });
}
