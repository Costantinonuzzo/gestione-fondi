/// Garanzie dei prodotti comprati: per legge in Italia il venditore risponde
/// dei difetti per 24 mesi dalla consegna (beni nuovi). Qui si tiene la data
/// di scadenza, si avvisa prima che scada e si propongono le garanzie dagli
/// acquisti "durevoli" (elettrodomestici, telefoni, computer, mobili...).
library;

import 'avvisi.dart';
import 'denaro.dart';

/// Mesi della garanzia legale sui beni nuovi.
const mesiGaranziaLegale = 24;

/// Avviso quando mancano al massimo questi giorni.
const giorniAvvisoGaranzia = 30;

/// Sotto questo importo non si propone la garanzia (cavi, piccoli accessori).
const minimoGaranziaCent = 3000;

/// Categorie (anche i loro figli) dove di solito c'e' una garanzia da ricordare.
const categorieDurevoli = <String>{
  'spesa.casa.arredamento.mobili',
  'spesa.casa.arredamento.elettrodomestici',
  'spesa.tecnologia.dispositivi',
  'spesa.cura_persona.sport.attrezzatura',
  'spesa.tempo_libero.svago.giochi_e_videogiochi',
  'spesa.shopping.acquisti.marketplace_online',
  'spesa.shopping.acquisti.casa',
  'spesa.shopping.acquisti.hobby',
};

/// Riparazioni e simili: non sono prodotti nuovi.
const _nonDurevoli = <String>{'spesa.tecnologia.dispositivi.riparazioni'};

bool eDurevole(String? chiave) {
  if (chiave == null || _nonDurevoli.contains(chiave)) return false;
  return categorieDurevoli.any((c) => chiave == c || chiave.startsWith('$c.'));
}

DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);

/// [acquisto] + [mesi], fermandosi all'ultimo giorno del mese (31/1 + 1 = 28/2 o 29/2).
DateTime scadenzaGaranzia(DateTime acquisto, {int mesi = mesiGaranziaLegale}) {
  final m = acquisto.month - 1 + mesi;
  final anno = acquisto.year + (m / 12).floor();
  final mese = m % 12 + 1;
  final ultimo = DateTime(anno, mese + 1, 0).day;
  return DateTime(anno, mese, acquisto.day > ultimo ? ultimo : acquisto.day);
}

enum StatoGaranzia { valida, inScadenza, scaduta }

class Garanzia {
  const Garanzia({
    required this.id,
    required this.spaceId,
    required this.prodotto,
    required this.dataAcquisto,
    required this.scadenza,
    this.negozio,
    this.transactionId,
    this.note,
  });

  final String id;
  final String spaceId;
  final String prodotto;
  final String? negozio;
  final DateTime dataAcquisto;
  final DateTime scadenza;
  final String? transactionId;
  final String? note;

  /// Giorni alla scadenza (negativi se gia' scaduta).
  int giorniAllaScadenza(DateTime oggi) => _giorno(scadenza).difference(_giorno(oggi)).inDays;

  StatoGaranzia stato(DateTime oggi) {
    final g = giorniAllaScadenza(oggi);
    if (g < 0) return StatoGaranzia.scaduta;
    if (g <= giorniAvvisoGaranzia * 2) return StatoGaranzia.inScadenza;
    return StatoGaranzia.valida;
  }

  /// Quota di tempo gia' passata, da 0 a 1 (per la barra).
  double trascorso(DateTime oggi) {
    final tot = _giorno(scadenza).difference(_giorno(dataAcquisto)).inDays;
    if (tot <= 0) return 1;
    final fatto = _giorno(oggi).difference(_giorno(dataAcquisto)).inDays;
    return (fatto / tot).clamp(0.0, 1.0);
  }
}

/// Un acquisto senza garanzia che potrebbe averne una.
class AcquistoDurevole {
  const AcquistoDurevole({
    required this.transactionId,
    required this.spaceId,
    required this.descrizione,
    required this.data,
    required this.importoCent,
    this.categoria,
    this.conScontrino = false,
  });

  final String transactionId;
  final String spaceId;
  final String descrizione;
  final DateTime data;

  /// Positivo.
  final int importoCent;
  final String? categoria;
  final bool conScontrino;
}

/// Acquisti degli ultimi 24 mesi in categorie durevoli, da [minimoGaranziaCent]
/// in su, senza garanzia e non scartati: prima quelli con lo scontrino, poi i
/// piu' recenti.
List<AcquistoDurevole> acquistiDaProporre(
  Iterable<AcquistoDurevole> acquisti, {
  required Set<String> giaCoperti,
  Set<String> scartati = const {},
  required DateTime oggi,
}) {
  final limite = scadenzaGaranzia(_giorno(oggi), mesi: -mesiGaranziaLegale);
  final out = [
    for (final a in acquisti)
      if (a.importoCent >= minimoGaranziaCent &&
          !a.data.isBefore(limite) &&
          !giaCoperti.contains(a.transactionId) &&
          !scartati.contains(a.transactionId))
        a,
  ];
  out.sort((a, b) {
    if (a.conScontrino != b.conScontrino) return a.conScontrino ? -1 : 1;
    return b.data.compareTo(a.data);
  });
  return out;
}

String _data(DateTime d) => '${d.day}/${d.month}/${d.year}';

/// Avvisa una volta quando una garanzia entra negli ultimi [giorniAvvisoGaranzia] giorni.
List<Avviso> avvisiGaranzie(Iterable<Garanzia> garanzie, {required DateTime oggi}) {
  final out = <Avviso>[];
  for (final g in garanzie) {
    final giorni = g.giorniAllaScadenza(oggi);
    if (giorni < 0 || giorni > giorniAvvisoGaranzia) continue;
    final s = g.scadenza;
    final dove = g.negozio == null || g.negozio!.trim().isEmpty ? 'al venditore' : 'a ${g.negozio!.trim()}';
    out.add(
      Avviso(
        chiave: 'garanzia:${g.id}:${s.year}-${s.month}-${s.day}',
        tipo: TipoAvviso.garanzia,
        titolo: giorni == 0
            ? 'La garanzia di ${g.prodotto.trim()} scade oggi'
            : 'La garanzia di ${g.prodotto.trim()} scade il ${_data(s)}',
        testo: 'Se ha un difetto, segnalalo $dove prima della scadenza. '
                '${g.transactionId == null ? '' : 'Lo scontrino e\' nel movimento del ${_data(g.dataAcquisto)}.'}'
            .trim(),
      ),
    );
  }
  return out;
}

/// Riepilogo per il riquadro: quante valide, quante in scadenza e il valore coperto.
class SituazioneGaranzie {
  const SituazioneGaranzie({required this.valide, required this.inScadenza, required this.prossima});

  final int valide;
  final int inScadenza;

  /// La prima che scade tra quelle non scadute.
  final Garanzia? prossima;

  bool get vuota => valide == 0 && inScadenza == 0;
}

SituazioneGaranzie situazioneGaranzie(Iterable<Garanzia> garanzie, {required DateTime oggi}) {
  var valide = 0, inScadenza = 0;
  Garanzia? prossima;
  for (final g in garanzie) {
    switch (g.stato(oggi)) {
      case StatoGaranzia.valida:
        valide++;
      case StatoGaranzia.inScadenza:
        inScadenza++;
      case StatoGaranzia.scaduta:
        continue;
    }
    if (prossima == null || g.scadenza.isBefore(prossima.scadenza)) prossima = g;
  }
  return SituazioneGaranzie(valide: valide, inScadenza: inScadenza, prossima: prossima);
}

/// Importo leggibile per le proposte ("Lavatrice, 399,00 €").
String descriviAcquisto(AcquistoDurevole a) => '${a.descrizione}, ${formattaEuro(a.importoCent)}';
