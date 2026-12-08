import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('stima: franchigia, limite e voci senza percentuale', () {
    final stime = stimaDetrazioni({
      'Spese sanitarie': 50000,
      'Spese veterinarie': 100000,
      'Erogazioni liberali': 3000,
      'Previdenza complementare': 600000,
      'Voce sconosciuta': 1000,
      'Asili nido': 0,
    });
    expect(stime.map((s) => s.voce), [
      'Previdenza complementare',
      'Spese veterinarie',
      'Spese sanitarie',
      'Erogazioni liberali',
      'Voce sconosciuta',
    ]);
    final sanitarie = stime.firstWhere((s) => s.voce == 'Spese sanitarie');
    expect(sanitarie.baseCent, 37089);
    expect(sanitarie.detrazioneCent, 7047);
    final veterinarie = stime.firstWhere((s) => s.voce == 'Spese veterinarie');
    expect(veterinarie.baseCent, 42089);
    expect(veterinarie.detrazioneCent, 7997);
    final previdenza = stime.firstWhere((s) => s.voce == 'Previdenza complementare');
    expect(previdenza.baseCent, 516457);
    expect(previdenza.detrazioneCent, isNull);
    expect(stime.firstWhere((s) => s.voce == 'Voce sconosciuta').detrazioneCent, isNull);
    // sotto la franchigia non si detrae nulla
    expect(stimaDetrazioni({'Spese sanitarie': 10000}).single.detrazioneCent, 0);
  });

  test('file Excel con riepilogo ed elenco', () {
    final xlsx = creaDetraibiliXlsx(2026, [
      SpesaDetraibile(
        id: 'a',
        data: DateTime(2026, 3, 2),
        voce: 'Spese sanitarie',
        categoria: 'Farmacia',
        descrizione: 'Farmacia Centrale',
        importoCent: 4550,
        conto: 'Conto personale',
        scontrini: const ['scontrini/2026-03-02 Farmacia Centrale.jpg'],
      ),
      SpesaDetraibile(
        id: 'b',
        data: DateTime(2026, 1, 10),
        voce: 'Spese sanitarie',
        categoria: 'Visite specialistiche',
        descrizione: 'Studio medico & C.',
        importoCent: 12000,
        conto: 'Conto personale',
      ),
    ]);
    final file = leggiZip(xlsx).map((k, v) => MapEntry(k, utf8.decode(v)));
    final workbook = file['xl/workbook.xml']!;
    expect(workbook, contains('name="Riepilogo"'));
    expect(workbook, contains('name="Spese"'));
    final riepilogo = file['xl/worksheets/sheet1.xml']!;
    expect(riepilogo, contains('Spese detraibili 2026'));
    expect(riepilogo, contains('<v>165.5</v>'));
    final elenco = file['xl/worksheets/sheet2.xml']!;
    expect(elenco, contains('Studio medico &amp; C.'));
    expect(elenco, contains('scontrini/2026-03-02 Farmacia Centrale.jpg'));
    // in ordine di data dentro la voce
    expect(elenco.indexOf('Studio medico'), lessThan(elenco.indexOf('Farmacia Centrale')));
  });
}
