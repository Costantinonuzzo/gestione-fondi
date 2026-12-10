/// Fondo di emergenza su misura: quanti mesi di spese tenere da parte (da 3 a
/// 9) secondo quanto sono sicure le entrate, quante persone dipendono da
/// quelle entrate e quanto pesano le spese fisse.
library;

/// Le risposte sulla propria situazione (null = non risposto).
class ProfiloFondo {
  const ProfiloFondo({
    this.lavoroStabile,
    this.dueRedditi,
    this.personeACarico,
    this.speseFissePesanti,
    this.variabilitaEntrate,
  });

  /// Contratto a tempo indeterminato o pensione (false: a termine, partita IVA, saltuario).
  final bool? lavoroStabile;

  /// In casa entrano due redditi.
  final bool? dueRedditi;

  /// Figli o altre persone a carico.
  final bool? personeACarico;

  /// Mutuo, affitto e altre spese fisse oltre la meta' delle entrate (anche dai dati).
  final bool? speseFissePesanti;

  /// Quanto cambiano le entrate da un mese all'altro: deviazione standard
  /// diviso media degli ultimi mesi (dai movimenti), null se non si sa.
  final double? variabilitaEntrate;

  /// Nessuna risposta data: il fondo consigliato e' quello generico.
  bool get senzaRisposte =>
      lavoroStabile == null && dueRedditi == null && personeACarico == null && speseFissePesanti == null;

  ProfiloFondo copia({
    bool? lavoroStabile,
    bool? dueRedditi,
    bool? personeACarico,
    bool? speseFissePesanti,
    double? variabilitaEntrate,
  }) =>
      ProfiloFondo(
        lavoroStabile: lavoroStabile ?? this.lavoroStabile,
        dueRedditi: dueRedditi ?? this.dueRedditi,
        personeACarico: personeACarico ?? this.personeACarico,
        speseFissePesanti: speseFissePesanti ?? this.speseFissePesanti,
        variabilitaEntrate: variabilitaEntrate ?? this.variabilitaEntrate,
      );

  Map<String, Object?> toJson() => {
        'lavoroStabile': lavoroStabile,
        'dueRedditi': dueRedditi,
        'personeACarico': personeACarico,
        'speseFissePesanti': speseFissePesanti,
      };

  static ProfiloFondo fromJson(Map<String, Object?> j) => ProfiloFondo(
        lavoroStabile: j['lavoroStabile'] as bool?,
        dueRedditi: j['dueRedditi'] as bool?,
        personeACarico: j['personeACarico'] as bool?,
        speseFissePesanti: j['speseFissePesanti'] as bool?,
      );
}

/// Mesi di spese del fondo: mai meno di 3, mai piu' di 9.
const mesiFondoMinimi = 3;
const mesiFondoMassimi = 9;

/// Il fondo consigliato quando non si sa nulla della situazione.
const mesiFondoGenerici = 6;

/// Sopra questa variabilita' le entrate contano come irregolari.
const variabilitaEntrateAlta = 0.25;

/// Quanti mesi di spese tenere da parte e perche'.
class FondoSuMisura {
  const FondoSuMisura({required this.mesi, required this.motivi, required this.suMisura});

  final int mesi;

  /// Una frase per ogni cosa che ha alzato (o tenuto basso) il fondo.
  final List<String> motivi;

  /// Calcolato dalle risposte (false: nessuna risposta, consiglio generico).
  final bool suMisura;

  /// Importo del fondo con queste spese mensili.
  int importoCent(int speseMensiliCent) => speseMensiliCent * mesi;

  /// Quanto manca con questi soldi liquidi (0 se ci sei gia').
  int mancanteCent({required int speseMensiliCent, required int liquidiCent}) {
    final m = importoCent(speseMensiliCent) - liquidiCent;
    return m > 0 ? m : 0;
  }

  /// Mesi per arrivarci mettendo da parte [risparmioMensileCent] al mese (null se non si risparmia).
  int? mesiPerArrivarci(
      {required int speseMensiliCent, required int liquidiCent, required int risparmioMensileCent}) {
    final manca = mancanteCent(speseMensiliCent: speseMensiliCent, liquidiCent: liquidiCent);
    if (manca == 0) return 0;
    if (risparmioMensileCent <= 0) return null;
    return (manca / risparmioMensileCent).ceil();
  }
}

/// Dalle risposte ai mesi: si parte da 3; +3 se le entrate non sono garantite
/// (o +1 se, senza risposta, cambiano molto da un mese all'altro); +1 con un
/// solo reddito in casa; +1 con persone a carico; +1 con spese fisse pesanti.
/// Con lavoro stabile e due redditi bastano 3 mesi. Senza risposte: 6 mesi.
FondoSuMisura calcolaFondoSuMisura(ProfiloFondo p) {
  if (p.senzaRisposte) {
    return const FondoSuMisura(
      mesi: mesiFondoGenerici,
      motivi: ['Senza sapere nulla della tua situazione, il consiglio generale è tra 3 e 6 mesi di spese.'],
      suMisura: false,
    );
  }
  var mesi = mesiFondoMinimi;
  final motivi = <String>[];
  if (p.lavoroStabile == false) {
    mesi += 3;
    motivi.add('Entrate non garantite (contratto a termine, partita IVA, lavoro saltuario): +3 mesi.');
  } else if (p.lavoroStabile == null && (p.variabilitaEntrate ?? 0) > variabilitaEntrateAlta) {
    mesi += 1;
    motivi.add('Le entrate cambiano molto da un mese all\'altro: +1 mese.');
  }
  if (p.dueRedditi == false) {
    mesi += 1;
    motivi.add('Un solo reddito in casa: +1 mese.');
  }
  if (p.personeACarico == true) {
    mesi += 1;
    motivi.add('Persone a carico: +1 mese.');
  }
  if (p.speseFissePesanti == true) {
    mesi += 1;
    motivi.add('Mutuo, affitto e spese fisse oltre la metà delle entrate: +1 mese.');
  }
  if (motivi.isEmpty) {
    motivi.add(
      p.lavoroStabile == true && p.dueRedditi == true
          ? 'Lavoro stabile e due redditi in casa: bastano 3 mesi di spese.'
          : 'Niente che chieda un fondo più grande: bastano 3 mesi di spese.',
    );
  }
  if (mesi > mesiFondoMassimi) mesi = mesiFondoMassimi;
  return FondoSuMisura(mesi: mesi, motivi: motivi, suMisura: true);
}

/// Variabilita' delle entrate: deviazione standard campionaria diviso media
/// degli importi mensili (null con meno di 3 mesi o media zero).
double? variabilitaEntrate(List<int> entrateMensiliCent) {
  final valori = entrateMensiliCent.where((v) => v > 0).toList();
  if (valori.length < 3) return null;
  final media = valori.fold<int>(0, (t, v) => t + v) / valori.length;
  if (media <= 0) return null;
  final somma = valori.fold<double>(0, (t, v) => t + (v - media) * (v - media));
  final dev = somma / (valori.length - 1);
  return _radice(dev) / media;
}

double _radice(double x) {
  if (x <= 0) return 0;
  var r = x;
  for (var i = 0; i < 60; i++) {
    r = (r + x / r) / 2;
  }
  return r;
}
