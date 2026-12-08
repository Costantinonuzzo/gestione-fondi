import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

final _oggi = DateTime(2026, 12, 9);

void main() {
  test('documento commerciale di un supermercato', () {
    const testo = '''
SUPERMERCATO ESEMPIO S.R.L.
Via Roma 1 - 00100 Roma
P.IVA 01234567890
DOCUMENTO COMMERCIALE
di vendita o prestazione
DESCRIZIONE IVA Prezzo(€)
LATTE INTERO 4% 1,29
PANE 10% 2,50
DETERSIVO 22% 6,99
SUBTOTALE 10,78
SCONTO -0,50
TOTALE COMPLESSIVO 10,28
di cui IVA 1,20
Pagamento elettronico 10,28
Importo pagato 10,28
08-12-2026 18:42
DOCUMENTO N. 0123-0456
''';
    final l = leggiTestoScontrino(testo, oggi: _oggi);
    expect(l.totaleCent, 1028);
    expect(l.data, DateTime(2026, 12, 8));
    expect(l.negozio, 'Supermercato Esempio');
  });

  test('totale nella riga dopo, data con il mese in lettere, euro col punto', () {
    const testo = '''
*** BAR CENTRALE ***
Tel. 06 1234567
CAPPUCCINO 1.60
CORNETTO 1.40
TOTALE EURO
3.00
CONTANTE 5.00
RESTO 2.00
7 DIC 2026 ORE 08:15
''';
    final l = leggiTestoScontrino(testo, oggi: _oggi);
    expect(l.totaleCent, 300);
    expect(l.data, DateTime(2026, 12, 7));
    expect(l.negozio, 'Bar Centrale');
  });

  test('senza parole chiave: l\'importo ripetuto; date future scartate', () {
    const testo = '''
FERRAMENTA ROSSI
VITI 3,50
COLLA 12,90
16,40
CARTA 16,40
SCADENZA 31/12/2027
DATA 02/12/26
''';
    final l = leggiTestoScontrino(testo, oggi: _oggi);
    expect(l.totaleCent, 1640);
    expect(l.data, DateTime(2026, 12, 2));
  });

  test('importi con le migliaia e niente da capire', () {
    expect(importiInRiga('TOTALE COMPLESSIVO 1.234,56'), [123456]);
    expect(importiInRiga('08.12.2026 12,00'), [1200]);
    expect(leggiTestoScontrino('ciao', oggi: _oggi).vuota, isTrue);
  });

  test('ricompone le righe dai pezzi riconosciuti', () {
    final testo = ricomponiRighe(const [
      PezzoTesto('10,28', sinistra: 300, alto: 101, basso: 121),
      PezzoTesto('TOTALE COMPLESSIVO', sinistra: 10, alto: 100, basso: 120),
      PezzoTesto('PANE', sinistra: 10, alto: 70, basso: 90),
      PezzoTesto('2,50', sinistra: 300, alto: 72, basso: 91),
    ]);
    expect(testo, 'PANE 2,50\nTOTALE COMPLESSIVO 10,28');
    expect(leggiTestoScontrino(testo, oggi: _oggi).totaleCent, 1028);
  });
}
