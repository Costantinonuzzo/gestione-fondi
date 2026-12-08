/// Spese detraibili per il 730: stima della detrazione per voce e file Excel
/// con l'elenco dei movimenti. Le regole sono indicative: i limiti cambiano
/// e alcuni valgono per persona (figlio, studente); va sempre verificato col
/// precompilato o col CAF.
library;

import 'dart:typed_data';

import 'xlsx.dart';

class RegolaDetrazione {
  const RegolaDetrazione({this.percentuale, this.franchigiaCent = 0, this.massimoCent, this.nota});

  /// 0,19 = 19%; null se dipende (es. erogazioni liberali) o se e' una deduzione.
  final double? percentuale;

  /// Parte della spesa che non si detrae (es. 129,11 euro per le spese sanitarie).
  final int franchigiaCent;

  /// Spesa massima su cui si calcola (null = nessun limite).
  final int? massimoCent;
  final String? nota;
}

/// Regole per voce, con i nomi usati nella tassonomia (rif730).
const regole730 = <String, RegolaDetrazione>{
  'Spese sanitarie': RegolaDetrazione(
    percentuale: 0.19,
    franchigiaCent: 12911,
    nota: 'Farmaci e dispositivi medici anche in contanti; visite ed esami con pagamento tracciabile.',
  ),
  'Spese veterinarie': RegolaDetrazione(percentuale: 0.19, franchigiaCent: 12911, massimoCent: 55000),
  'Spese di istruzione':
      RegolaDetrazione(percentuale: 0.19, massimoCent: 100000, nota: 'Limite per ogni studente.'),
  'Spese universitarie': RegolaDetrazione(
    percentuale: 0.19,
    nota: 'Per le università non statali il limite lo fissa ogni anno il Ministero.',
  ),
  'Attivita sportive ragazzi': RegolaDetrazione(
    percentuale: 0.19,
    massimoCent: 21000,
    nota: 'Per ragazzi dai 5 ai 18 anni, limite per ogni ragazzo.',
  ),
  'Asili nido': RegolaDetrazione(percentuale: 0.19, massimoCent: 63200, nota: 'Limite per ogni figlio.'),
  'Abbonamento trasporto pubblico': RegolaDetrazione(percentuale: 0.19, massimoCent: 25000),
  'Interessi passivi mutuo prima casa': RegolaDetrazione(
    percentuale: 0.19,
    massimoCent: 400000,
    nota: 'Si detraggono solo gli interessi, non tutta la rata: guarda la certificazione della banca.',
  ),
  'Premi assicurativi': RegolaDetrazione(
    percentuale: 0.19,
    massimoCent: 53000,
    nota:
        'Limite delle polizze vita e infortuni; altre polizze hanno limiti diversi, la RC auto non si detrae.',
  ),
  'Erogazioni liberali': RegolaDetrazione(
    nota: 'Dal 19% al 35% secondo l\'ente che riceve: conserva la ricevuta.',
  ),
  'Previdenza complementare': RegolaDetrazione(
    massimoCent: 516457,
    nota: 'Si deduce dal reddito: il risparmio dipende dalla tua aliquota IRPEF.',
  ),
};

const notaGenerale730 =
    'Stima indicativa: servono pagamenti tracciabili (tranne farmaci e dispositivi medici) e le detrazioni '
    'si riducono sopra i 120.000 euro di reddito. Controlla sempre il 730 precompilato o chiedi al CAF.';

class StimaVoce730 {
  const StimaVoce730({required this.voce, required this.spesaCent, required this.regola});
  final String voce;
  final int spesaCent;
  final RegolaDetrazione? regola;

  /// Spesa su cui si calcola: oltre la franchigia, fino al limite.
  int get baseCent {
    final r = regola;
    if (r == null) return spesaCent;
    var base = spesaCent;
    final massimo = r.massimoCent;
    if (massimo != null && base > massimo) base = massimo;
    base -= r.franchigiaCent;
    return base < 0 ? 0 : base;
  }

  /// Detrazione stimata (null se non calcolabile).
  int? get detrazioneCent {
    final p = regola?.percentuale;
    return p == null ? null : (baseCent * p).round();
  }
}

/// Stima per voce, dalla spesa piu' alta.
List<StimaVoce730> stimaDetrazioni(Map<String, int> spesePerVoce) => [
      for (final e in spesePerVoce.entries)
        if (e.value > 0) StimaVoce730(voce: e.key, spesaCent: e.value, regola: regole730[e.key]),
    ]..sort((a, b) => b.spesaCent.compareTo(a.spesaCent));

/// Una spesa detraibile con i dati utili per la dichiarazione.
class SpesaDetraibile {
  const SpesaDetraibile({
    required this.id,
    required this.data,
    required this.voce,
    required this.categoria,
    required this.descrizione,
    required this.importoCent,
    required this.conto,
    this.scontrini = const [],
  });

  final String id;
  final DateTime data;
  final String voce;
  final String categoria;
  final String descrizione;

  /// Positivo (spesa netta); negativo per un rimborso.
  final int importoCent;
  final String conto;

  /// Nomi dei file degli scontrini (come nello zip esportato).
  final List<String> scontrini;
}

/// File Excel con il riepilogo per voce e l'elenco delle spese.
Uint8List creaDetraibiliXlsx(
  int anno,
  List<SpesaDetraibile> spese, {
  List<int> Function(List<int>)? comprimi,
}) {
  final perVoce = <String, int>{};
  for (final s in spese) {
    perVoce.update(s.voce, (v) => v + s.importoCent, ifAbsent: () => s.importoCent);
  }
  final stime = stimaDetrazioni(perVoce);

  final riepilogo = Foglio('Riepilogo', larghezze: const [36, 16, 16, 18, 70], righeBloccate: 3)
    ..riga([Cella.testo('Spese detraibili $anno', stile: Stile.titolo)])
    ..riga([const Cella.testo(notaGenerale730, stile: Stile.sottotitolo)])
    ..riga([
      const Cella.testo('Voce', stile: Stile.intestazione),
      const Cella.testo('Spesa', stile: Stile.intestazioneNumero),
      const Cella.testo('Considerata', stile: Stile.intestazioneNumero),
      const Cella.testo('Detrazione stimata', stile: Stile.intestazioneNumero),
      const Cella.testo('Note', stile: Stile.intestazione),
    ]);
  var totale = 0, detrazione = 0;
  for (final s in stime) {
    totale += s.spesaCent;
    detrazione += s.detrazioneCent ?? 0;
    riepilogo.riga([
      Cella.testo(s.voce),
      Cella.euro(s.spesaCent),
      Cella.euro(s.baseCent),
      if (s.detrazioneCent case final d?) Cella.euro(d) else const Cella.testo('—'),
      Cella.testo(s.regola?.nota ?? ''),
    ]);
  }
  riepilogo.riga([
    const Cella.testo('Totale', stile: Stile.grassetto),
    Cella.euro(totale, grassetto: true),
    null,
    Cella.euro(detrazione, grassetto: true),
  ]);

  final elenco = Foglio('Spese', larghezze: const [12, 30, 30, 44, 14, 20, 40], righeBloccate: 1)
    ..riga([
      const Cella.testo('Data', stile: Stile.intestazione),
      const Cella.testo('Voce 730', stile: Stile.intestazione),
      const Cella.testo('Categoria', stile: Stile.intestazione),
      const Cella.testo('Descrizione', stile: Stile.intestazione),
      const Cella.testo('Importo', stile: Stile.intestazioneNumero),
      const Cella.testo('Conto', stile: Stile.intestazione),
      const Cella.testo('Scontrini', stile: Stile.intestazione),
    ]);
  final ordinate = [...spese]..sort((a, b) {
      final v = a.voce.compareTo(b.voce);
      return v != 0 ? v : a.data.compareTo(b.data);
    });
  for (final s in ordinate) {
    elenco.riga([
      Cella.data(s.data),
      Cella.testo(s.voce),
      Cella.testo(s.categoria),
      Cella.testo(s.descrizione),
      Cella.euro(s.importoCent),
      Cella.testo(s.conto),
      Cella.testo(s.scontrini.isEmpty ? 'no' : s.scontrini.join(', ')),
    ]);
  }
  elenco.filtro = (0, ordinate.length, 7);

  return creaXlsx([riepilogo, elenco], comprimi: comprimi);
}
