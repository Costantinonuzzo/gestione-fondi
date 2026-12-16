/// Previsione del saldo a fine mese: saldo di oggi, scadenze ancora da pagare
/// (e entrate fisse attese) e spese variabili stimate dalla media recente.
library;

import 'dart:math' as math;

import 'giorni.dart';
import 'ricorrenze.dart';

DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);

/// Una scadenza (spesa o entrata fissa) con i pagamenti gia' collegati.
class ScadenzaPrevista {
  const ScadenzaPrevista({
    required this.id,
    required this.nome,
    required this.importoCent,
    required this.frequenza,
    required this.inizio,
    this.fine,
    this.pagamenti = const [],
    this.stimato = false,
    this.importiPagati = const [],
  });

  final String id;
  final String nome;

  /// Con segno: negativo per le spese, positivo per le entrate.
  final int importoCent;
  final Frequenza frequenza;
  final DateTime inizio;
  final DateTime? fine;
  final List<DateTime> pagamenti;

  /// Importo che cambia di volta in volta (bollette di luce e gas): la
  /// previsione usa [importoStimatoScadenza] sui pagamenti gia' fatti.
  final bool stimato;

  /// Pagamenti collegati con il loro importo (con segno).
  final List<(DateTime, int)> importiPagati;

  /// Importo atteso per la scadenza del giorno [data].
  int importoPer(DateTime data) => stimato
      ? importoStimatoScadenza(importoCent: importoCent, pagati: importiPagati, data: data)
      : importoCent;
}

/// Importo atteso di una scadenza il cui prezzo cambia (bollette): la media dei
/// pagamenti dello stesso periodo dell'anno prima (entro 45 giorni), cosi' la
/// bolletta del gas d'inverno pesa come l'inverno scorso; altrimenti la media
/// degli ultimi 3 pagamenti; senza pagamenti, [importoCent] inserito a mano.
int importoStimatoScadenza({
  required int importoCent,
  required List<(DateTime, int)> pagati,
  required DateTime data,
}) {
  final segno = importoCent.sign;
  final validi = [
    for (final (d, v) in pagati)
      if (v != 0 && (segno == 0 || v.sign == segno) && _giorno(d).isBefore(_giorno(data))) (_giorno(d), v),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  if (validi.isEmpty) return importoCent;
  int media(Iterable<int> v) => (v.fold<int>(0, (t, x) => t + x) / v.length).round();
  final annoPrima = DateTime(data.year - 1, data.month, data.day);
  final stagione = [
    for (final (d, v) in validi)
      if (giorniTra(annoPrima, d).abs() <= 45) v,
  ];
  if (stagione.isNotEmpty) return media(stagione);
  return media(validi.skip(validi.length > 3 ? validi.length - 3 : 0).map((x) => x.$2));
}

/// Movimento atteso tra oggi e la fine del periodo.
class VocePrevista {
  const VocePrevista({
    required this.scadenzaId,
    required this.nome,
    required this.data,
    required this.importoCent,
    this.inRitardo = false,
  });

  final String scadenzaId;
  final String nome;

  /// Giorno in cui e' atteso (per quelle in ritardo: oggi).
  final DateTime data;
  final int importoCent;

  /// Era da pagare prima di oggi e il pagamento non risulta ancora.
  final bool inRitardo;
}

class Previsione {
  Previsione._({
    required this.oggi,
    required this.al,
    required this.saldoOggiCent,
    required this.voci,
    required this.spesaGiornalieraCent,
    required this.fattoreStagionale,
    required this.andamento,
    required this.scartoGiornalieroCent,
  });

  /// Calcola la previsione da [oggi] ad [al] (di solito l'ultimo giorno del mese).
  /// [spesaGiornalieraCent]: spese variabili medie al giorno (numero negativo), o null se non stimabili.
  /// [scartoGiornalieroCent]: quanto le spese variabili ballano da un giorno
  /// all'altro ([deviazioneGiornaliera]): da' la fascia della previsione.
  /// [fattoreStagionale]: di quanto questo mese dell'anno pesa di solito piu'
  /// (o meno) dei mesi recenti su cui e' fatta la media (1 = uguale).
  factory Previsione.calcola({
    required DateTime oggi,
    required DateTime al,
    required int saldoOggiCent,
    required List<ScadenzaPrevista> scadenze,
    int? spesaGiornalieraCent,
    int? scartoGiornalieroCent,
    double fattoreStagionale = 1,
  }) {
    final o = _giorno(oggi);
    final fine = _giorno(al);
    final voci = <VocePrevista>[];
    for (final s in scadenze) {
      final toll = (s.frequenza.giorniPeriodo ~/ 3).clamp(1, 10);
      final pagati = [for (final p in s.pagamenti) _giorno(p)];
      bool coperta(DateTime d) => pagati.any((p) => giorniTra(d, p).abs() <= toll);
      // quella appena passata e non pagata (come nello stato delle scadenze)
      final stato = statoScadenza(
        frequenza: s.frequenza,
        inizio: s.inizio,
        fine: s.fine,
        pagamenti: s.pagamenti,
        oggi: o,
      );
      final aperta = stato.scadenzaAperta;
      if (aperta != null && aperta.isBefore(o)) {
        voci.add(VocePrevista(
            scadenzaId: s.id, nome: s.nome, data: o, importoCent: s.importoPer(aperta), inRitardo: true));
      }
      for (final d in occorrenze(s.frequenza, s.inizio, dal: o, al: fine, fine: s.fine)) {
        if (coperta(d)) continue;
        voci.add(VocePrevista(scadenzaId: s.id, nome: s.nome, data: d, importoCent: s.importoPer(d)));
      }
    }
    voci.sort((a, b) {
      final c = a.data.compareTo(b.data);
      return c != 0 ? c : a.importoCent.compareTo(b.importoCent);
    });

    // saldo previsto alla fine di ogni giorno, da oggi ad al
    final andamento = <int>[];
    var saldo = saldoOggiCent;
    final giornaliera = ((spesaGiornalieraCent ?? 0) * fattoreStagionale).round();
    for (var g = o; !g.isAfter(fine); g = DateTime(g.year, g.month, g.day + 1)) {
      for (final v in voci.where((v) => v.data == g)) {
        saldo += v.importoCent;
      }
      // oggi le spese variabili sono gia' in parte nel saldo: si contano dai giorni dopo
      if (g != o) saldo += giornaliera;
      andamento.add(saldo);
    }
    return Previsione._(
      oggi: o,
      al: fine,
      saldoOggiCent: saldoOggiCent,
      voci: voci,
      spesaGiornalieraCent: spesaGiornalieraCent,
      fattoreStagionale: spesaGiornalieraCent == null ? 1 : fattoreStagionale,
      andamento: andamento,
      scartoGiornalieroCent:
          spesaGiornalieraCent == null || scartoGiornalieroCent == null ? null : scartoGiornalieroCent.abs(),
    );
  }

  final DateTime oggi;
  final DateTime al;
  final int saldoOggiCent;
  final List<VocePrevista> voci;

  /// Spese variabili medie al giorno dei mesi recenti (negativo), null se non stimabili.
  final int? spesaGiornalieraCent;

  /// Correzione stagionale applicata alla media recente (1 = nessuna).
  final double fattoreStagionale;

  /// Spese variabili al giorno usate nella previsione: la media recente
  /// corretta per la stagione.
  int? get spesaGiornalieraStagionaleCent =>
      spesaGiornalieraCent == null ? null : (spesaGiornalieraCent! * fattoreStagionale).round();

  /// La stagione cambia la stima di almeno il 5%.
  bool get conStagione => spesaGiornalieraCent != null && (fattoreStagionale - 1).abs() >= 0.05;

  /// Saldo previsto alla fine di ogni giorno da [oggi] ad [al].
  final List<int> andamento;

  /// Scarto tipico delle spese variabili di un giorno (null senza stima).
  final int? scartoGiornalieroCent;

  /// C'e' una fascia attorno alla previsione.
  bool get conFascia => scartoGiornalieroCent != null && giorniRimanenti > 0;

  /// Mezza ampiezza della fascia dopo [giorniDopo] giorni: lo scarto di un
  /// giorno cresce con la radice dei giorni, come una somma di giornate
  /// indipendenti (una giornata cara e una tranquilla si compensano in parte).
  int _scarto(int giorniDopo) {
    final s = scartoGiornalieroCent;
    if (s == null || giorniDopo <= 0) return 0;
    return (s * math.sqrt(giorniDopo)).round();
  }

  /// Saldo previsto nel caso di spese variabili piu' alte del solito, giorno per giorno.
  List<int> get andamentoBasso => [for (var k = 0; k < andamento.length; k++) andamento[k] - _scarto(k)];

  /// Saldo previsto nel caso di spese variabili piu' basse del solito: al
  /// massimo come se non ce ne fossero affatto.
  List<int> get andamentoAlto => [
        for (var k = 0; k < andamento.length; k++)
          math.min(andamento[k] + _scarto(k), andamento[k] - (spesaGiornalieraCent ?? 0) * k),
      ];

  int get saldoFinaleBassoCent => andamentoBasso.last;
  int get saldoFinaleAltoCent => andamentoAlto.last;

  List<DateTime> get giorni => [
        for (var i = 0; i < andamento.length; i++) DateTime(oggi.year, oggi.month, oggi.day + i),
      ];

  int get giorniRimanenti => andamento.length - 1;
  int get usciteFisseCent => voci.where((v) => v.importoCent < 0).fold(0, (t, v) => t + v.importoCent);
  int get entrateFisseCent => voci.where((v) => v.importoCent > 0).fold(0, (t, v) => t + v.importoCent);
  int get speseVariabiliCent => (spesaGiornalieraStagionaleCent ?? 0) * giorniRimanenti;
  int get saldoFinaleCent => andamento.last;

  /// Giorno in cui il saldo previsto e' piu' basso, e quanto.
  ({DateTime giorno, int saldoCent}) get minimo {
    var i = 0;
    for (var k = 1; k < andamento.length; k++) {
      if (andamento[k] < andamento[i]) i = k;
    }
    return (giorno: DateTime(oggi.year, oggi.month, oggi.day + i), saldoCent: andamento[i]);
  }

  /// Primo giorno in cui il saldo previsto va sotto zero (null se non ci va).
  /// Puo' venire molto prima del [minimo]: e' il giorno da cui servono soldi.
  DateTime? get primoSottoZero {
    for (var k = 0; k < andamento.length; k++) {
      if (andamento[k] < 0) return DateTime(oggi.year, oggi.month, oggi.day + k);
    }
    return null;
  }
}

/// Spese variabili giorno per giorno da movimenti singoli (uscite negative,
/// rimborsi positivi), con le spese una tantum ridimensionate: un acquisto
/// molto piu' grande del solito (un elettrodomestico, un regalo importante)
/// pesa come la soglia, cioe' 3 volte il 90° percentile delle spese (almeno
/// [sogliaMinimaCent]). Con meno di 20 spese non si tocca nulla.
Map<DateTime, int> speseVariabiliPerGiorno(
  Iterable<(DateTime, int)> movimenti, {
  int sogliaMinimaCent = 10000,
}) {
  final uscite = [
    for (final (_, v) in movimenti)
      if (v < 0) -v,
  ]..sort();
  int? soglia;
  if (uscite.length >= 20) {
    final p90 = uscite[((uscite.length * 0.9).ceil() - 1).clamp(0, uscite.length - 1)];
    soglia = p90 * 3 < sogliaMinimaCent ? sogliaMinimaCent : p90 * 3;
  }
  final out = <DateTime, int>{};
  for (final (d, v) in movimenti) {
    final g = _giorno(d);
    final valore = soglia != null && v < -soglia ? -soglia : v;
    out[g] = (out[g] ?? 0) + valore;
  }
  return out;
}

/// Spese variabili giorno per giorno negli ultimi [giorni] giorni prima di
/// oggi (i giorni senza spese valgono zero), o null con meno di [minimoGiorni]
/// giorni di dati. Base comune di [spesaGiornalieraMedia] e [deviazioneGiornaliera].
List<int>? _giornate({
  required Map<DateTime, int> movimenti,
  required DateTime oggi,
  DateTime? primoGiorno,
  int giorni = 90,
  int minimoGiorni = 14,
}) {
  final o = _giorno(oggi);
  var dal = DateTime(o.year, o.month, o.day - giorni);
  if (primoGiorno != null && _giorno(primoGiorno).isAfter(dal)) dal = _giorno(primoGiorno);
  final coperti = giorniTra(dal, o);
  if (coperti < minimoGiorni) return null;
  final out = List<int>.filled(coperti, 0);
  for (final e in movimenti.entries) {
    final g = _giorno(e.key);
    if (!g.isBefore(dal) && g.isBefore(o)) out[giorniTra(dal, g)] += e.value;
  }
  return out;
}

/// Spesa variabile media al giorno (negativa) dai movimenti non legati a
/// scadenze degli ultimi [giorni] giorni prima di oggi. [movimenti]: giorno ->
/// somma di uscite e rimborsi senza scadenza. [primoGiorno]: primo giorno con
/// dati. Null se ci sono meno di [minimoGiorni] giorni di dati.
int? spesaGiornalieraMedia({
  required Map<DateTime, int> movimenti,
  required DateTime oggi,
  DateTime? primoGiorno,
  int giorni = 90,
  int minimoGiorni = 14,
}) {
  final giornate = _giornate(
    movimenti: movimenti,
    oggi: oggi,
    primoGiorno: primoGiorno,
    giorni: giorni,
    minimoGiorni: minimoGiorni,
  );
  if (giornate == null) return null;
  final somma = giornate.fold<int>(0, (t, v) => t + v);
  return (somma / giornate.length).round().clamp(-1 << 40, 0);
}

/// Quanto le spese variabili di un giorno si scostano di solito dalla media
/// (deviazione standard, in centesimi, mai negativa), sugli stessi giorni di
/// [spesaGiornalieraMedia]. Null con pochi dati.
int? deviazioneGiornaliera({
  required Map<DateTime, int> movimenti,
  required DateTime oggi,
  DateTime? primoGiorno,
  int giorni = 90,
  int minimoGiorni = 14,
}) {
  final giornate = _giornate(
    movimenti: movimenti,
    oggi: oggi,
    primoGiorno: primoGiorno,
    giorni: giorni,
    minimoGiorni: minimoGiorni,
  );
  if (giornate == null || giornate.length < 2) return null;
  final media = giornate.fold<int>(0, (t, v) => t + v) / giornate.length;
  final varianza = giornate.fold<double>(0, (t, v) => t + (v - media) * (v - media)) / (giornate.length - 1);
  return math.sqrt(varianza).round();
}
