/// Dove arrivano i risparmi fra 1, 3, 5 e 10 anni: interessi composti al netto
/// della ritenuta e valore reale a prezzi di oggi, tolta l'inflazione.
library;

import 'dart:math' as math;

import 'giacenze.dart' show ritenutaInteressi;

/// Ultimo dato ISTAT sui prezzi al consumo (indice NIC, stima provvisoria):
/// variazione su un anno e inflazione di fondo (senza energia e alimentari freschi).
const inflazioneUltimaIstat = 5.5;
const inflazioneDiFondoIstat = 1.8;
const inflazioneIstatAggiornataAl = 'novembre 2026';

/// Obiettivo di inflazione della BCE nel medio periodo.
const inflazioneObiettivoBce = 2.0;

/// Orizzonti standard della proiezione.
const anniProiezione = [1, 3, 5, 10];

/// Un punto della proiezione.
class PuntoProiezione {
  const PuntoProiezione({
    required this.anni,
    required this.versatoCent,
    required this.capitaleCent,
    required this.valoreRealeCent,
  });

  final int anni;

  /// Capitale di partenza piu' tutti i versamenti fatti fino a qui.
  final int versatoCent;

  /// Quanto c'e' sul conto, interessi netti compresi.
  final int capitaleCent;

  /// Quanto vale quel capitale a prezzi di oggi, tolta l'inflazione.
  final int valoreRealeCent;

  int get interessiNettiCent => capitaleCent - versatoCent;

  /// Quanto potere d'acquisto si mangia l'inflazione.
  int get perditaInflazioneCent => capitaleCent - valoreRealeCent;

  /// Il capitale vale piu' di quanto versato anche a prezzi di oggi.
  bool get cresceDavvero => valoreRealeCent > versatoCent;
}

/// Proietta [capitaleCent] con [versamentoMensileCent] al mese (a fine mese)
/// e un tasso lordo annuo [tassoLordo] in percentuale, capitalizzando ogni
/// mese al netto della [ritenuta]; il valore reale sconta [inflazione] % l'anno.
List<PuntoProiezione> proiettaRisparmio({
  required int capitaleCent,
  int versamentoMensileCent = 0,
  double tassoLordo = 0,
  double ritenuta = ritenutaInteressi,
  double inflazione = inflazioneObiettivoBce,
  List<int> anni = anniProiezione,
}) {
  // anni non positivi o ripetuti non avrebbero mai un punto e fermerebbero gli altri
  final ordinati = anni.where((a) => a > 0).toSet().toList()..sort();
  if (ordinati.isEmpty) return const [];
  final tassoMensile = tassoLordo / 100 * (1 - ritenuta) / 12;
  var capitale = capitaleCent.toDouble();
  var versato = capitaleCent.toDouble();
  final punti = <PuntoProiezione>[];
  var prossimo = 0;
  for (var mese = 1; mese <= ordinati.last * 12; mese++) {
    capitale = capitale * (1 + tassoMensile) + versamentoMensileCent;
    versato += versamentoMensileCent;
    if (mese == ordinati[prossimo] * 12) {
      final anniQui = ordinati[prossimo];
      punti.add(
        PuntoProiezione(
          anni: anniQui,
          versatoCent: versato.round(),
          capitaleCent: capitale.round(),
          valoreRealeCent: (capitale / math.pow(1 + inflazione / 100, anniQui)).round(),
        ),
      );
      prossimo++;
    }
  }
  return punti;
}

/// Rendimento reale annuo in percentuale: tasso netto di ritenuta, tolta
/// l'inflazione (formula esatta, non la semplice differenza).
double rendimentoReale(double tassoLordo,
    {double ritenuta = ritenutaInteressi, double inflazione = inflazioneObiettivoBce}) {
  final netto = tassoLordo / 100 * (1 - ritenuta);
  return ((1 + netto) / (1 + inflazione / 100) - 1) * 100;
}

/// Anni perche' i prezzi raddoppino con questa [inflazione] (null se zero o negativa).
double? anniPerRaddoppioPrezzi(double inflazione) =>
    inflazione <= 0 ? null : math.log(2) / math.log(1 + inflazione / 100);
