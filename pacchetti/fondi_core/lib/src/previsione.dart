/// Previsione del saldo a fine mese: saldo di oggi, scadenze ancora da pagare
/// (e entrate fisse attese) e spese variabili stimate dalla media recente.
library;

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
  });

  final String id;
  final String nome;

  /// Con segno: negativo per le spese, positivo per le entrate.
  final int importoCent;
  final Frequenza frequenza;
  final DateTime inizio;
  final DateTime? fine;
  final List<DateTime> pagamenti;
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
    required this.andamento,
  });

  /// Calcola la previsione da [oggi] ad [al] (di solito l'ultimo giorno del mese).
  /// [spesaGiornalieraCent]: spese variabili medie al giorno (numero negativo), o null se non stimabili.
  factory Previsione.calcola({
    required DateTime oggi,
    required DateTime al,
    required int saldoOggiCent,
    required List<ScadenzaPrevista> scadenze,
    int? spesaGiornalieraCent,
  }) {
    final o = _giorno(oggi);
    final fine = _giorno(al);
    final voci = <VocePrevista>[];
    for (final s in scadenze) {
      final toll = (s.frequenza.giorniPeriodo ~/ 3).clamp(1, 10);
      final pagati = [for (final p in s.pagamenti) _giorno(p)];
      bool coperta(DateTime d) => pagati.any((p) => p.difference(d).inDays.abs() <= toll);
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
            scadenzaId: s.id, nome: s.nome, data: o, importoCent: s.importoCent, inRitardo: true));
      }
      for (final d in occorrenze(s.frequenza, s.inizio, dal: o, al: fine, fine: s.fine)) {
        if (coperta(d)) continue;
        voci.add(VocePrevista(scadenzaId: s.id, nome: s.nome, data: d, importoCent: s.importoCent));
      }
    }
    voci.sort((a, b) {
      final c = a.data.compareTo(b.data);
      return c != 0 ? c : a.importoCent.compareTo(b.importoCent);
    });

    // saldo previsto alla fine di ogni giorno, da oggi ad al
    final andamento = <int>[];
    var saldo = saldoOggiCent;
    final giornaliera = spesaGiornalieraCent ?? 0;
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
      andamento: andamento,
    );
  }

  final DateTime oggi;
  final DateTime al;
  final int saldoOggiCent;
  final List<VocePrevista> voci;
  final int? spesaGiornalieraCent;

  /// Saldo previsto alla fine di ogni giorno da [oggi] ad [al].
  final List<int> andamento;

  List<DateTime> get giorni => [
        for (var i = 0; i < andamento.length; i++) DateTime(oggi.year, oggi.month, oggi.day + i),
      ];

  int get giorniRimanenti => andamento.length - 1;
  int get usciteFisseCent => voci.where((v) => v.importoCent < 0).fold(0, (t, v) => t + v.importoCent);
  int get entrateFisseCent => voci.where((v) => v.importoCent > 0).fold(0, (t, v) => t + v.importoCent);
  int get speseVariabiliCent => (spesaGiornalieraCent ?? 0) * giorniRimanenti;
  int get saldoFinaleCent => andamento.last;

  /// Giorno in cui il saldo previsto e' piu' basso, e quanto.
  ({DateTime giorno, int saldoCent}) get minimo {
    var i = 0;
    for (var k = 1; k < andamento.length; k++) {
      if (andamento[k] < andamento[i]) i = k;
    }
    return (giorno: DateTime(oggi.year, oggi.month, oggi.day + i), saldoCent: andamento[i]);
  }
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
  final o = _giorno(oggi);
  var dal = DateTime(o.year, o.month, o.day - giorni);
  if (primoGiorno != null && _giorno(primoGiorno).isAfter(dal)) dal = _giorno(primoGiorno);
  final coperti = o.difference(dal).inDays;
  if (coperti < minimoGiorni) return null;
  var somma = 0;
  for (final e in movimenti.entries) {
    final g = _giorno(e.key);
    if (!g.isBefore(dal) && g.isBefore(o)) somma += e.value;
  }
  return (somma / coperti).round().clamp(-1 << 40, 0);
}
