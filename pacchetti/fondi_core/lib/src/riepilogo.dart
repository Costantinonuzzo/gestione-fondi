/// Riepilogo di un import, usato nell'anteprima prima del salvataggio.
library;

import 'revolut.dart';

class RiepilogoImport {
  RiepilogoImport._(this.entrateCent, this.usciteCent, this.girocontiCent, this.commissioniCent,
      this.rimborsiCent, this.movimenti, this.dal, this.al, this.cointestatoSuggerito);

  /// Somma dei movimenti in entrata (esclusi giroconti e rimborsi).
  final int entrateCent;

  /// Somma delle uscite come numero positivo (commissioni incluse, rimborsi sottratti).
  final int usciteCent;

  /// Saldo netto dei giroconti (verso cointestato e salvadanai).
  final int girocontiCent;
  final int commissioniCent;
  final int rimborsiCent;
  final int movimenti;
  final DateTime? dal;
  final DateTime? al;

  /// La controparte con due titolari che compare piu' spesso: probabile conto cointestato.
  final String? cointestatoSuggerito;

  factory RiepilogoImport.da(EsitoImportRevolut esito) {
    var entrate = 0, uscite = 0, giro = 0, comm = 0, rimb = 0;
    DateTime? dal, al;
    final candidati = <String, int>{};
    for (final m in esito.movimenti) {
      switch (m.tipo) {
        case TipoMovimento.entrata:
          entrate += m.importoCent;
        case TipoMovimento.uscita:
          uscite -= m.importoCent;
          if (m.eCommissione) comm -= m.importoCent;
        case TipoMovimento.rimborso:
          rimb += m.importoCent;
          uscite -= m.importoCent;
        case TipoMovimento.giroconto:
          giro += m.importoCent;
      }
      if (dal == null || m.data.isBefore(dal)) dal = m.data;
      if (al == null || m.data.isAfter(al)) al = m.data;
      if (m.probabileContoCointestato && m.controparte != null) {
        candidati.update(m.controparte!, (v) => v + 1, ifAbsent: () => 1);
      }
    }
    String? suggerito;
    if (candidati.isNotEmpty) {
      suggerito = candidati.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    }
    return RiepilogoImport._(
        entrate, uscite, giro, comm, rimb, esito.movimenti.length, dal, al, suggerito);
  }
}
