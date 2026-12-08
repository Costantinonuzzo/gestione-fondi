/// Flusso dei soldi (da dove arrivano, dove vanno) e calendario delle spese
/// giorno per giorno.
library;

enum TipoNodo {
  /// Un'entrata (stipendio, rimborso...).
  entrata,

  /// Le spese hanno superato le entrate: la differenza viene dai risparmi.
  daiRisparmi,

  /// Una categoria di spesa.
  spesa,

  /// Versamenti verso risparmi e obiettivi (non contano come spese).
  accantonato,

  /// Entrate non spese nel periodo.
  rimasto,
}

class NodoFlusso {
  const NodoFlusso(this.nome, this.cent, this.tipo);
  final String nome;

  /// Positivo.
  final int cent;
  final TipoNodo tipo;

  @override
  String toString() => 'NodoFlusso($nome, $cent, ${tipo.name})';
}

class FlussoSoldi {
  const FlussoSoldi({required this.ingressi, required this.uscite});

  /// A sinistra, dal piu' grande; "Dai risparmi" sempre in fondo.
  final List<NodoFlusso> ingressi;

  /// A destra, dal piu' grande; "Messo da parte" e "Rimasto" in fondo.
  final List<NodoFlusso> uscite;

  /// Le due colonne hanno lo stesso totale.
  int get totaleCent => ingressi.fold(0, (t, n) => t + n.cent);
  bool get vuoto => totaleCent == 0;
}

List<NodoFlusso> _raggruppa(Map<String, int> valori, TipoNodo tipo, String altre, int massimo) {
  final ordinati = [
    for (final e in valori.entries)
      if (e.value > 0) e,
  ]..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
  if (ordinati.length <= massimo) return [for (final e in ordinati) NodoFlusso(e.key, e.value, tipo)];
  return [
    for (final e in ordinati.take(massimo - 1)) NodoFlusso(e.key, e.value, tipo),
    NodoFlusso(altre, ordinati.skip(massimo - 1).fold(0, (t, e) => t + e.value), tipo),
  ];
}

/// [entrate] e [spese] per nome (valori positivi; quelli <= 0 non contano).
/// Le categorie oltre [massimo] finiscono in "Altre". Le colonne si pareggiano
/// con "Rimasto" (entrate non spese) o "Dai risparmi" (spese oltre le entrate).
FlussoSoldi calcolaFlusso({
  required Map<String, int> entrate,
  required Map<String, int> spese,
  int accantonatoCent = 0,
  int massimo = 6,
}) {
  final ingressi = _raggruppa(entrate, TipoNodo.entrata, 'Altre entrate', massimo);
  final uscite = [
    ..._raggruppa(spese, TipoNodo.spesa, 'Altre spese', massimo),
    if (accantonatoCent > 0) NodoFlusso('Messo da parte', accantonatoCent, TipoNodo.accantonato),
  ];
  final dentro = ingressi.fold(0, (t, n) => t + n.cent);
  final fuori = uscite.fold(0, (t, n) => t + n.cent);
  if (dentro > fuori) uscite.add(NodoFlusso('Rimasto', dentro - fuori, TipoNodo.rimasto));
  if (fuori > dentro) ingressi.add(NodoFlusso('Dai risparmi', fuori - dentro, TipoNodo.daiRisparmi));
  return FlussoSoldi(ingressi: ingressi, uscite: uscite);
}

// ---------------------------------------------------------------------------
// Calendario
// ---------------------------------------------------------------------------

class GiornoSpese {
  const GiornoSpese(this.giorno, this.spesoCent, this.movimenti, this.livello);
  final DateTime giorno;

  /// Spesa netta del giorno (0 se nessuna spesa o se i rimborsi la superano).
  final int spesoCent;
  final int movimenti;

  /// 0 = niente spese; da 1 a 4 sempre piu' spesa (quartili dei giorni con spese).
  final int livello;
}

class CalendarioSpese {
  const CalendarioSpese(this.mese, this.giorni);

  /// Primo giorno del mese.
  final DateTime mese;

  /// Tutti i giorni del mese, in ordine.
  final List<GiornoSpese> giorni;

  int get totaleCent => giorni.fold(0, (t, g) => t + g.spesoCent);
  int get giorniConSpese => giorni.where((g) => g.spesoCent > 0).length;

  /// Giorni senza spese fino a [oggi] compreso (i giorni futuri non contano).
  int giorniSenzaSpese(DateTime oggi) {
    final o = DateTime(oggi.year, oggi.month, oggi.day);
    return giorni.where((g) => g.spesoCent == 0 && !g.giorno.isAfter(o)).length;
  }

  GiornoSpese? get piuCaro {
    GiornoSpese? m;
    for (final g in giorni) {
      if (g.spesoCent > 0 && (m == null || g.spesoCent > m.spesoCent)) m = g;
    }
    return m;
  }

  /// Caselle vuote prima del giorno 1 in una griglia che parte dal lunedi'.
  int get vuotePrima => mese.weekday - 1;
}

/// [perGiorno]: giorno del mese -> (spesa netta in centesimi, numero di movimenti).
CalendarioSpese calendarioSpese(DateTime mese, Map<int, (int, int)> perGiorno) {
  final primo = DateTime(mese.year, mese.month);
  final quanti = DateTime(mese.year, mese.month + 1, 0).day;
  final valori = [
    for (final v in perGiorno.values)
      if (v.$1 > 0) v.$1,
  ]..sort();
  int quantile(double q) => valori[((valori.length - 1) * q).round()];
  int livello(int cent) {
    if (cent <= 0) return 0;
    if (valori.length < 4) {
      final r = cent / valori.last;
      return r > 0.75 ? 4 : (r > 0.5 ? 3 : (r > 0.25 ? 2 : 1));
    }
    if (cent <= quantile(0.25)) return 1;
    if (cent <= quantile(0.5)) return 2;
    if (cent <= quantile(0.75)) return 3;
    return 4;
  }

  return CalendarioSpese(primo, [
    for (var d = 1; d <= quanti; d++)
      () {
        final (cent, n) = perGiorno[d] ?? (0, 0);
        final speso = cent > 0 ? cent : 0;
        return GiornoSpese(DateTime(mese.year, mese.month, d), speso, n, livello(speso));
      }(),
  ]);
}
