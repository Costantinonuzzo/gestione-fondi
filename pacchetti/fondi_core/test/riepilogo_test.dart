import 'dart:io';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final csv = File('test/dati/revolut_it_esempio.csv').readAsStringSync();

  test('suggerisce il cointestato e riepiloga senza configurazione', () {
    final r = RiepilogoImport.da(leggiEstrattoRevolut(csv));
    expect(r.cointestatoSuggerito, 'MARIO ROSSI & ANNA BIANCHI');
  });

  test('con il cointestato configurato i totali tornano', () {
    final r = RiepilogoImport.da(
        leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']));
    expect(r.movimenti, 14);
    expect(r.entrateCent, 180000);
    // 9,99 canone + 4,20 bar + 20 + 35 + 7,99 + 18,50 x2 + 15 dal salvadanaio - 7,99 rimborso
    expect(r.usciteCent, 999 + 420 + 2000 + 3500 + 799 + 1850 * 2 + 1500 - 799);
    expect(r.commissioniCent, 999);
    expect(r.rimborsiCent, 799);
    expect(r.girocontiCent, -150000 + 420 + 1000 - 1000);
    expect(r.dal, DateTime(2026, 11, 1, 9));
    expect(r.al, DateTime(2026, 11, 22, 16, 28, 16));
    // entrate - uscite + giroconti = variazione totale dei saldi (Attuale +208,01, Risparmi -25)
    expect(r.entrateCent - r.usciteCent + r.girocontiCent, 20801 - 2500);
  });
}
