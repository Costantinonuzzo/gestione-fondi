/// Riconosce nei movimenti i pagamenti che si ripetono (abbonamenti,
/// bollette, canoni, stipendio) e li propone come scadenze.
library;

import 'dart:math' as math;

import 'giorni.dart';
import 'regole.dart';
import 'ricorrenze.dart';
import 'settori.dart' show riconosciFornitore;

class MovimentoStorico {
  const MovimentoStorico({
    required this.id,
    required this.data,
    required this.importoCent,
    required this.tipo,
    required this.descrizione,
    required this.accountId,
    required this.spaceId,
    this.categoryId,
    this.recurrenceId,
  });
  final String id;
  final DateTime data;
  final int importoCent;
  final String tipo;
  final String descrizione;
  final String accountId;
  final String spaceId;
  final String? categoryId;
  final String? recurrenceId;
}

class RicorrenzaProposta {
  RicorrenzaProposta({
    required this.nome,
    required this.testo,
    required this.frequenza,
    required this.importoCent,
    required this.importoVariabile,
    required this.inizio,
    required this.ultima,
    required this.prossima,
    required this.movimenti,
    required this.accountId,
    required this.spaceId,
    this.categoryId,
  });

  /// Descrizione del movimento piu' recente (es. "Netflix").
  final String nome;

  /// Testo normalizzato con cui riconoscere i prossimi pagamenti.
  final String testo;
  final Frequenza frequenza;

  /// Importo dell'ultimo pagamento, con segno.
  final int importoCent;

  /// Gli importi cambiano da un pagamento all'altro (es. bollette).
  final bool importoVariabile;
  final DateTime inizio;
  final DateTime ultima;
  final DateTime? prossima;
  final List<String> movimenti;
  final String accountId;
  final String spaceId;
  final String? categoryId;

  bool get entrata => importoCent > 0;
}

/// Fasce di intervallo (in giorni) riconosciute, dalla piu' breve.
const _fasce = <(Frequenza, int, int)>[
  (Frequenza.settimanale, 6, 8),
  (Frequenza.mensile, 26, 35),
  (Frequenza.bimestrale, 55, 66),
  (Frequenza.trimestrale, 84, 98),
  (Frequenza.semestrale, 170, 195),
  (Frequenza.annuale, 350, 380),
];

/// Propone le ricorrenze trovate nei movimenti.
/// [testiGiaCoperti]: testi normalizzati di scadenze gia' esistenti, da non riproporre.
List<RicorrenzaProposta> rilevaRicorrenze(
  Iterable<MovimentoStorico> movimenti, {
  required DateTime oggi,
  Set<String> testiGiaCoperti = const {},
}) {
  final gruppi = <String, List<MovimentoStorico>>{};
  for (final m in movimenti) {
    if (m.recurrenceId != null || (m.tipo != 'uscita' && m.tipo != 'entrata') || m.importoCent == 0) continue;
    final testo = normalizzaTesto(m.descrizione);
    if (testo.isEmpty || testiGiaCoperti.contains(testo)) continue;
    final chiave = '${m.spaceId}|${m.accountId}|$testo|${m.importoCent > 0}';
    (gruppi[chiave] ??= []).add(m);
  }

  final proposte = <RicorrenzaProposta>[];
  for (final elenco in gruppi.values) {
    elenco.sort((a, b) => a.data.compareTo(b.data));
    // un pagamento al giorno: i doppioni dello stesso giorno non sono una ricorrenza
    final perGiorno = <DateTime, MovimentoStorico>{};
    for (final m in elenco) {
      perGiorno.putIfAbsent(DateTime(m.data.year, m.data.month, m.data.day), () => m);
    }
    final serie = perGiorno.values.toList();
    if (serie.length < 2) continue;

    final intervalli = [
      for (var i = 1; i < serie.length; i++) giorniTra(serie[i - 1].data, serie[i].data),
    ];
    final ordinati = [...intervalli]..sort();
    final mediano = ordinati[ordinati.length ~/ 2];
    final fascia = _fasce.where((f) => mediano >= f.$2 && mediano <= f.$3).firstOrNull;
    if (fascia == null) continue;
    final (frequenza, min, max) = fascia;
    // un pagamento in ritardo allunga un intervallo e accorcia il successivo
    final margine = (frequenza.giorniPeriodo ~/ 3).clamp(2, 10);
    final nellaFascia = intervalli.where((g) => g >= min - margine && g <= max + margine).length;
    if (nellaFascia < (intervalli.length * 0.75).ceil()) continue;

    final importi = [for (final m in serie) m.importoCent.abs()]..sort();
    final medianoImporto = importi[importi.length ~/ 2];
    final tuttiUguali = importi.first == importi.last;
    final scarto = frequenza == Frequenza.settimanale ? 0.10 : 0.35;
    if (importi.any((i) => (i - medianoImporto).abs() > medianoImporto * scarto)) continue;
    // un abbonamento che ha cambiato prezzo qualche volta (sempre X, poi sempre Y...)
    // ha un importo fisso, non "variabile come una bolletta": cosi' il controllo
    // abbonamenti puo' segnalare il prossimo rincaro
    final variabile = !tuttiUguali && !ePrezzoAScalini([for (final m in serie) m.importoCent.abs()]);

    final breve = frequenza == Frequenza.settimanale || frequenza == Frequenza.mensile;
    final ultimo = serie.last;
    var minimo = frequenza == Frequenza.settimanale ? 4 : (breve && !tuttiUguali ? 3 : 2);
    if (riconosciFornitore(ultimo.descrizione, importoCent: ultimo.importoCent) == null) {
      // senza un fornitore conosciuto servono piu' prove: due pagamenti a mesi di
      // distanza possono essere un caso, e un bonifico a una persona non e' un abbonamento
      if (!breve && minimo < 3) minimo = 3;
      if (sembraNomeDiPersona(ultimo.descrizione) && minimo < 4) minimo = 4;
    }
    if (serie.length < minimo) continue;

    // ricorrenza interrotta: nessun pagamento da piu' di un periodo e mezzo
    if (giorniTra(ultimo.data, oggi) > frequenza.giorniPeriodo * 1.5) continue;

    final regolare = Frequenza(frequenza.unita,
        intervallo: frequenza.intervallo,
        giorno: frequenza.unita == UnitaFrequenza.settimana ? null : ultimo.data.day);
    final categoria = serie.reversed.map((m) => m.categoryId).whereType<String>().firstOrNull;
    proposte.add(RicorrenzaProposta(
      nome: ultimo.descrizione,
      testo: normalizzaTesto(ultimo.descrizione),
      frequenza: regolare,
      importoCent: ultimo.importoCent,
      importoVariabile: variabile,
      inizio: DateTime(ultimo.data.year, ultimo.data.month, ultimo.data.day),
      ultima: ultimo.data,
      prossima: prossimaData(regolare, ultimo.data, oggi),
      movimenti: [for (final m in serie) m.id],
      accountId: ultimo.accountId,
      spaceId: ultimo.spaceId,
      categoryId: categoria,
    ));
  }
  proposte.sort((a, b) => b.importoCent.abs().compareTo(a.importoCent.abs()));
  return proposte;
}

/// La descrizione sembra il nome di una persona (un bonifico a un amico, non
/// un abbonamento): da due a quattro parole di sole lettere, ognuna con
/// l'iniziale maiuscola oppure tutte maiuscole, senza numeri ne' sigle di
/// societa'.
bool sembraNomeDiPersona(String descrizione) {
  final parole = descrizione.trim().split(RegExp(r'\s+'));
  if (parole.length < 2 || parole.length > 4) return false;
  const societa = {
    'srl', 'srls', 'spa', 'snc', 'sas', 'ss', 'sapa', 'ltd', 'plc', 'gmbh', 'inc', 'llc', 'bv', 'nv', 'ag', //
    'sa', 'sl', 'sarl', 'coop', 'onlus', 'aps', 'asd', 'shop', 'store', 'market', 'bar', 'cafe', 'caffe',
    'pizzeria', 'ristorante', 'trattoria', 'farmacia', 'studio', 'hotel', 'club', 'service', 'services',
  };
  final lettere = RegExp(r"^[A-Za-zÀ-ÖØ-öø-ÿ'’.\-]+$");
  var tutteMaiuscole = 0;
  for (final p in parole) {
    if (!lettere.hasMatch(p)) return false;
    if (societa.contains(p.replaceAll(RegExp(r"[.'’\-]"), '').toLowerCase())) return false;
    if (p == p.toUpperCase()) {
      tutteMaiuscole++;
    } else if (p[0] != p[0].toUpperCase() || p.substring(1) != p.substring(1).toLowerCase()) {
      return false;
    }
  }
  return tutteMaiuscole == 0 || tutteMaiuscole == parole.length;
}

/// Il movimento e' un pagamento di questa scadenza? Stesso spazio, verso
/// coerente e descrizione che contiene il testo di riconoscimento; con
/// [importoEsatto] (acquisti a rate) anche lo stesso importo.
bool eUnPagamento({
  required String testoScadenza,
  required int importoScadenzaCent,
  required String descrizione,
  String? note,
  required int importoCent,
  required String tipo,
  bool importoEsatto = false,
}) {
  if (tipo == 'giroconto') return false;
  if ((importoScadenzaCent < 0) != (importoCent < 0)) return false;
  // una rata e' sempre uguale: altri acquisti con lo stesso servizio non sono suoi pagamenti
  if (importoEsatto && importoCent.abs() != importoScadenzaCent.abs()) return false;
  final t = normalizzaTesto(testoScadenza);
  if (t.isEmpty) return false;
  return normalizzaTesto('$descrizione ${note ?? ''}').contains(t);
}

/// Gli importi (in ordine di data) sono un prezzo fisso cambiato poche volte:
/// tratti di pagamenti uguali, con al piu' un cambio ogni sei pagamenti (e
/// almeno uno). Una bolletta, che cambia quasi a ogni pagamento, non lo e'.
bool ePrezzoAScalini(List<int> importi) {
  if (importi.length < 2 || importi.toSet().length < 2) return false;
  var cambi = 0;
  for (var i = 1; i < importi.length; i++) {
    if (importi[i] != importi[i - 1]) cambi++;
  }
  return cambi <= math.max(1, importi.length ~/ 6);
}
