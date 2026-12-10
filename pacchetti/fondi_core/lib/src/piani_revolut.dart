/// Il piano Revolut conviene? Solo per gli interessi del deposito: quanto rende
/// in piu' di Standard ogni piano con questo saldo e quanto costa il canone.
library;

import 'giacenze.dart' show ritenutaInteressi;
import 'interessi_deposito.dart';

/// Listino dei canoni mensili da cui vengono [canoneMensileRevolutCent].
const canoniRevolutAggiornatiAl = 'dicembre 2026';

/// Canone mensile del piano in centesimi (pagamento mensile).
int canoneMensileRevolutCent(PianoRevolut piano) => switch (piano) {
      PianoRevolut.standard => 0,
      PianoRevolut.plus => 399,
      PianoRevolut.premium => 999,
      PianoRevolut.metal => 1599,
      PianoRevolut.ultra => 5500,
    };

/// Interessi netti di un anno sul deposito con [saldoCent] fermo e questo
/// piano (lordo per fasce, meno la ritenuta; la capitalizzazione giornaliera
/// aggiunge qualche centesimo e qui non si conta).
int interessiNettiAnnuiCent(
  int saldoCent,
  PianoRevolut piano, {
  bool cointestato = false,
  double ritenuta = ritenutaInteressi,
}) =>
    (lordoAnnuo(saldoCent, scaglioniRevolut(piano, cointestato: cointestato)) * (1 - ritenuta)).round();

/// Un piano a confronto con lo stesso saldo.
class ConfrontoPiano {
  const ConfrontoPiano({
    required this.piano,
    required this.nettiAnnoCent,
    required this.canoneAnnoCent,
    required this.inPiuDiStandardCent,
    required this.tassoMedio,
  });

  final PianoRevolut piano;
  final int nettiAnnoCent;
  final int canoneAnnoCent;

  /// Interessi netti in piu' rispetto a Standard.
  final int inPiuDiStandardCent;

  /// Tasso lordo medio su questo saldo.
  final double tassoMedio;

  /// Interessi netti meno canone: quanto resta davvero in un anno.
  int get risultatoCent => nettiAnnoCent - canoneAnnoCent;

  /// Il canone si ripaga con i soli interessi in piu'.
  bool get siRipaga => inPiuDiStandardCent >= canoneAnnoCent;
}

/// Tutti i piani con [saldoCent] sul deposito, dal risultato migliore al peggiore.
List<ConfrontoPiano> confrontaPianiRevolut(int saldoCent, {bool cointestato = false}) {
  final standard = interessiNettiAnnuiCent(saldoCent, PianoRevolut.standard, cointestato: cointestato);
  final confronti = [
    for (final p in PianoRevolut.values)
      ConfrontoPiano(
        piano: p,
        nettiAnnoCent: interessiNettiAnnuiCent(saldoCent, p, cointestato: cointestato),
        canoneAnnoCent: canoneMensileRevolutCent(p) * 12,
        inPiuDiStandardCent: interessiNettiAnnuiCent(saldoCent, p, cointestato: cointestato) - standard,
        tassoMedio: tassoMedio(saldoCent, scaglioniRevolut(p, cointestato: cointestato)),
      ),
  ];
  confronti.sort((a, b) => b.risultatoCent.compareTo(a.risultatoCent));
  return confronti;
}

/// Saldo massimo considerato nel cercare il pareggio (1.000.000 €).
const _saldoMassimoCent = 100000000;

/// Il saldo da cui gli interessi in piu' rispetto a Standard ripagano il
/// canone del [piano] in un anno: 0 per Standard, null se non ci si arriva
/// nemmeno con 1.000.000 € (per esempio Plus, che ha gli stessi tassi di Standard).
int? saldoDiPareggioRevolut(PianoRevolut piano, {bool cointestato = false}) {
  final canone = canoneMensileRevolutCent(piano) * 12;
  if (canone == 0) return 0;
  int inPiu(int saldo) =>
      interessiNettiAnnuiCent(saldo, piano, cointestato: cointestato) -
      interessiNettiAnnuiCent(saldo, PianoRevolut.standard, cointestato: cointestato);
  if (inPiu(_saldoMassimoCent) < canone) return null;
  var basso = 0;
  var alto = _saldoMassimoCent;
  while (alto - basso > 100) {
    final mezzo = (basso + alto) ~/ 2;
    if (inPiu(mezzo) >= canone) {
      alto = mezzo;
    } else {
      basso = mezzo;
    }
  }
  return (alto / 10000).ceil() * 10000;
}
