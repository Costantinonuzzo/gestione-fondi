/// Quanto si puo' spendere senza toccare le scadenze in arrivo e il piano di
/// risparmio: il saldo disponibile, meno le spese fisse attese fino al prossimo
/// stipendio (o a fine mese), meno quello che il piano chiede ancora di mettere
/// da parte. Diviso per i giorni che restano, diventa "quanto al giorno".
library;

import 'giorni.dart';
import 'previsione.dart';

class Spendibile {
  const Spendibile({
    required this.oggi,
    required this.fino,
    required this.saldoCent,
    required this.speseFisseCent,
    required this.entrateFisseCent,
    required this.pianoCent,
    required this.alProssimoStipendio,
    this.spesaGiornalieraMediaCent,
    this.voci = const [],
  });

  final DateTime oggi;

  /// Ultimo giorno coperto: il giorno prima del prossimo stipendio, o la fine
  /// del mese se non ci sono entrate fisse in arrivo.
  final DateTime fino;

  /// Saldo dei conti di tutti i giorni (deposito e salvadanai esclusi).
  final int saldoCent;

  /// Scadenze da pagare fino a [fino], in negativo (anche quelle in ritardo).
  final int speseFisseCent;

  /// Entrate fisse attese prima di [fino] (quasi sempre zero: lo stipendio chiude il periodo).
  final int entrateFisseCent;

  /// Quanto il piano di risparmio chiede ancora di mettere da parte questo mese.
  final int pianoCent;

  /// Vero se [fino] e' dettato da un'entrata fissa in arrivo.
  final bool alProssimoStipendio;

  /// Spesa variabile media al giorno (negativa), per il confronto "di solito".
  final int? spesaGiornalieraMediaCent;

  /// Le scadenze contate, dalla prima.
  final List<VocePrevista> voci;

  int get spendibileCent => saldoCent + speseFisseCent + entrateFisseCent - pianoCent;

  /// Giorni coperti, oggi compreso.
  int get giorni => giorniTra(oggi, fino) + 1;

  /// Quanto al giorno, se resta qualcosa.
  int get alGiornoCent => spendibileCent <= 0 ? 0 : spendibileCent ~/ giorni;

  /// Il saldo non copre nemmeno scadenze e piano.
  bool get inRosso => spendibileCent < 0;

  /// Il saldo copre le scadenze ma non tutto il piano: spendendo si rinuncia a parte del risparmio.
  bool get soloConIlPiano => !inRosso ? false : saldoCent + speseFisseCent + entrateFisseCent >= 0;

  /// Rispetto a quanto si spende di solito al giorno: sotto 1 si deve
  /// stringere, sopra 1 c'e' margine (null senza media).
  double? get rispettoAlSolito {
    final media = spesaGiornalieraMediaCent;
    if (media == null || media >= 0) return null;
    return alGiornoCent / -media;
  }
}

/// Calcola lo spendibile dalla previsione di fine mese ([previsione], gia' sui
/// soli conti di tutti i giorni) e da quanto manca al piano del mese
/// ([pianoMancanteCent], mai negativo).
Spendibile calcolaSpendibile({required Previsione previsione, int pianoMancanteCent = 0}) {
  final oggi = previsione.oggi;
  // il prossimo stipendio (entrata fissa dopo oggi) chiude il periodo
  VocePrevista? stipendio;
  for (final v in previsione.voci) {
    if (v.importoCent > 0 && !v.inRitardo && v.data.isAfter(oggi)) {
      stipendio = v;
      break;
    }
  }
  final fino = stipendio == null ? previsione.al : piuGiorni(stipendio.data, -1);
  final voci = [
    for (final v in previsione.voci)
      if (!v.data.isAfter(fino)) v,
  ];
  return Spendibile(
    oggi: oggi,
    fino: fino,
    saldoCent: previsione.saldoOggiCent,
    speseFisseCent: voci.where((v) => v.importoCent < 0).fold(0, (t, v) => t + v.importoCent),
    entrateFisseCent: voci.where((v) => v.importoCent > 0).fold(0, (t, v) => t + v.importoCent),
    pianoCent: pianoMancanteCent < 0 ? 0 : pianoMancanteCent,
    alProssimoStipendio: stipendio != null,
    spesaGiornalieraMediaCent: previsione.spesaGiornalieraCent,
    voci: voci,
  );
}
