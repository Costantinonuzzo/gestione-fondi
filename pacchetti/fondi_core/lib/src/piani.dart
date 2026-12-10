/// Budget mensili per categoria e obiettivi di risparmio: i calcoli.
library;

import 'dart:math' as math;

import 'giorni.dart';

enum StatoBudget {
  /// Entro il limite e al ritmo giusto.
  ok,

  /// Oltre l'80% del limite, o al ritmo attuale lo supererai a fine mese.
  attenzione,

  /// Limite superato.
  superato,
}

int _giorniNelMese(DateTime m) => DateTime(m.year, m.month + 1, 0).day;

class AndamentoBudget {
  AndamentoBudget._(this.limiteCent, this.spesoCent, this.previstoCent, this.stato);

  /// [spesoCent] positivo (spesa netta del mese). [mese] = primo giorno del mese.
  /// [fissoCent]: la parte dello speso che non si ripete nel mese (affitto,
  /// bollette, abbonamenti gia' pagati): non va proiettata sui giorni che restano.
  /// [attesoCent]: spese fisse ancora da pagare entro fine mese (positivo).
  factory AndamentoBudget({
    required int limiteCent,
    required int spesoCent,
    required DateTime mese,
    required DateTime oggi,
    int fissoCent = 0,
    int attesoCent = 0,
  }) {
    final inCorso = oggi.year == mese.year && oggi.month == mese.month;
    final giorni = _giorniNelMese(mese);
    var previsto = spesoCent;
    if (inCorso) {
      previsto += math.max(0, attesoCent);
      // nei primi giorni la proiezione delle spese variabili non dice ancora nulla
      if (oggi.day >= 5 && oggi.day < giorni) {
        final variabile = math.max(0, spesoCent - math.max(0, fissoCent));
        previsto += (variabile * (giorni - oggi.day) / oggi.day).round();
      }
    }
    final StatoBudget stato;
    if (spesoCent > limiteCent) {
      stato = StatoBudget.superato;
    } else if (limiteCent > 0 && (spesoCent >= limiteCent * 0.8 || (inCorso && previsto > limiteCent))) {
      stato = StatoBudget.attenzione;
    } else {
      stato = StatoBudget.ok;
    }
    return AndamentoBudget._(limiteCent, spesoCent, previsto, stato);
  }

  final int limiteCent;
  final int spesoCent;

  /// Spesa a fine mese se si continua al ritmo dei giorni passati: le spese
  /// variabili proiettate sui giorni che restano, piu' le fisse gia' pagate e
  /// quelle ancora attese.
  final int previstoCent;
  final StatoBudget stato;

  int get restanteCent => limiteCent - spesoCent;

  /// Quota del limite gia' spesa (puo' superare 1).
  double get quota => limiteCent <= 0 ? (spesoCent > 0 ? 1 : 0) : spesoCent / limiteCent;
}

/// Mesi passati che contano per il riporto di un budget.
const mesiRiporto = 12;

/// Avanzo accumulato da un limite con riporto: la somma di limite - speso dei
/// mesi passati (al massimo gli ultimi [mesiRiporto]). Negativo se si e' speso
/// piu' del limite: lo sforamento si recupera nei mesi dopo.
int riportoBudget(int limiteCent, List<int> spesoMesiPassati) {
  final mesi = spesoMesiPassati.length > mesiRiporto
      ? spesoMesiPassati.sublist(spesoMesiPassati.length - mesiRiporto)
      : spesoMesiPassati;
  return mesi.fold<int>(0, (t, speso) => t + limiteCent - speso);
}

/// Come si distribuiscono le entrate di un mese normale tra spese fisse,
/// limiti del budget e soldi da mettere da parte: quello che resta e' libero
/// ("non assegnato"); se e' negativo si e' assegnato piu' di quanto entra.
class AssegnazioneMese {
  const AssegnazioneMese({
    required this.entrateCent,
    required this.fisseCent,
    required this.limitiCent,
    required this.accantonamentiCent,
  });

  /// Entrate di un mese normale (0 = non note: niente da assegnare).
  final int entrateCent;

  /// Spese fisse al mese (scadenze) fuori dalle categorie con un limite.
  final int fisseCent;

  /// Somma dei limiti del budget, senza gli avanzi riportati.
  final int limitiCent;

  /// Da mettere da parte ogni mese per obiettivi e viaggi.
  final int accantonamentiCent;

  int get assegnatoCent => fisseCent + limitiCent + accantonamentiCent;
  int get nonAssegnatoCent => entrateCent - assegnatoCent;
  bool get calcolabile => entrateCent > 0;
  bool get inEccesso => calcolabile && nonAssegnatoCent < 0;

  /// Quota delle entrate gia' assegnata (puo' superare 1).
  double get quotaAssegnata => entrateCent <= 0 ? 0 : assegnatoCent / entrateCent;
}

/// Limite proposto da una serie di spese mensili (positive): la media,
/// arrotondata per eccesso ai 5 euro. Null se non c'e' spesa.
int? limiteSuggerito(List<int> speseMensili) {
  if (speseMensili.isEmpty) return null;
  final media = speseMensili.fold<int>(0, (t, v) => t + v) / speseMensili.length;
  if (media <= 0) return null;
  const passo = 500;
  return (media / passo).ceil() * passo;
}

class AndamentoObiettivo {
  AndamentoObiettivo({
    required this.obiettivoCent,
    required this.versatoCent,
    required DateTime oggi,
    this.scadenza,
    DateTime? inizio,
    this.ritmoMensileCent,
  })  : _oggi = DateTime(oggi.year, oggi.month, oggi.day),
        _inizio = inizio == null ? null : DateTime(inizio.year, inizio.month, inizio.day);

  final int obiettivoCent;
  final int versatoCent;
  final DateTime? scadenza;

  /// Quanto si e' messo da parte in media al mese negli ultimi mesi (null = non noto).
  final int? ritmoMensileCent;
  final DateTime _oggi;
  final DateTime? _inizio;

  bool get raggiunto => versatoCent >= obiettivoCent;
  int get mancanteCent => raggiunto ? 0 : obiettivoCent - versatoCent;
  double get quota => obiettivoCent <= 0 ? 0 : (versatoCent / obiettivoCent).clamp(0, 1).toDouble();

  bool get scaduto => scadenza != null && !raggiunto && scadenza!.isBefore(_oggi);

  /// Mesi da oggi alla scadenza, contando il mese in corso (almeno 1).
  int? get mesiRimasti {
    final s = scadenza;
    if (s == null) return null;
    final mesi = (s.year - _oggi.year) * 12 + s.month - _oggi.month + (s.day >= _oggi.day ? 1 : 0);
    return mesi < 1 ? 1 : mesi;
  }

  /// Quanto mettere da parte ogni mese per arrivare in tempo.
  int? get alMeseCent {
    final m = mesiRimasti;
    if (m == null || raggiunto) return null;
    return (mancanteCent / m).ceil();
  }

  /// Quanto si dovrebbe aver versato oggi andando a ritmo costante
  /// dall'inizio alla scadenza. Null se mancano le date.
  int? get attesoOggiCent {
    final s = scadenza, i = _inizio;
    if (s == null || i == null || !s.isAfter(i)) return null;
    final totale = giorniTra(i, s);
    final passati = giorniTra(i, _oggi).clamp(0, totale);
    return (obiettivoCent * passati / totale).round();
  }

  /// In ritardo rispetto al ritmo costante (di oltre il 5% dell'obiettivo).
  bool get inRitardo {
    final atteso = attesoOggiCent;
    return atteso != null && !raggiunto && atteso - versatoCent > obiettivoCent * 0.05;
  }

  /// Mese (primo giorno) in cui si arriva all'obiettivo continuando al
  /// [ritmoMensileCent] degli ultimi mesi. Null se raggiunto o se il ritmo
  /// non e' positivo (o porta oltre 50 anni).
  DateTime? get dataPrevista {
    final r = ritmoMensileCent;
    if (raggiunto || r == null || r <= 0) return null;
    final mesi = (mancanteCent / r).ceil();
    if (mesi > 600) return null;
    return DateTime(_oggi.year, _oggi.month + mesi);
  }

  /// Mesi tra la data prevista e la scadenza: positivi = in ritardo, negativi = in anticipo.
  int? get mesiOltreScadenza {
    final p = dataPrevista, s = scadenza;
    if (p == null || s == null) return null;
    return (p.year - s.year) * 12 + p.month - s.month;
  }
}

/// Media mensile di una variazione su [giorni] giorni (es. versamenti degli
/// ultimi 90 giorni). Null con meno di 3 settimane di dati.
int? ritmoMensile({required int variazioneCent, required int giorni}) =>
    giorni < 21 ? null : (variazioneCent * 30.44 / giorni).round();
