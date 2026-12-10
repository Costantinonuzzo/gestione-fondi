/// Salute finanziaria: un punteggio da 0 a 100 fatto di pochi indicatori
/// semplici (quanto si risparmia, quanti mesi copre il fondo emergenza, quanto
/// pesano le spese fisse, mesi in rosso, debiti), ognuno con una spiegazione.
library;

import 'dart:math' as math;

import 'consigli.dart';
import 'denaro.dart';
import 'fondo_emergenza.dart';
import 'ricorrenze.dart';

enum LivelloSalute { buono, discreto, attenzione }

/// Un indicatore della salute finanziaria.
class IndicatoreSalute {
  const IndicatoreSalute({
    required this.chiave,
    required this.nome,
    required this.valore,
    required this.livello,
    required this.punti,
    required this.massimo,
    required this.spiegazione,
  });

  /// risparmio | fondo | fisse | rosso | debiti
  final String chiave;
  final String nome;

  /// Valore leggibile, es. "18%" o "2,4 mesi".
  final String valore;
  final LivelloSalute livello;
  final int punti;
  final int massimo;

  /// Cosa vuol dire e cosa fare, in una o due frasi.
  final String spiegazione;
}

/// Quanti mesi di spese coprono i soldi liquidi.
class FondoEmergenza {
  const FondoEmergenza({
    required this.liquidiCent,
    required this.speseMensiliCent,
    required this.soloEssenziali,
    this.mesiObiettivo = 6,
    this.suMisura = false,
  });

  /// Conti correnti (se positivi) e risparmi.
  final int liquidiCent;

  /// Spese essenziali al mese (o tutte le spese, se le categorie essenziali non ci sono).
  final int speseMensiliCent;
  final bool soloEssenziali;

  /// Mesi di spese che il fondo dovrebbe coprire (6 in generale, da 3 a 9 su misura).
  final int mesiObiettivo;

  /// L'obiettivo viene dalle risposte sulla propria situazione.
  final bool suMisura;

  double get mesiCoperti => speseMensiliCent <= 0 ? 0 : liquidiCent / speseMensiliCent;
  int get treMesiCent => speseMensiliCent * 3;
  int get seiMesiCent => speseMensiliCent * 6;
  int get obiettivoCent => speseMensiliCent * mesiObiettivo;

  /// Quanto manca per arrivare a [mesi] mesi; 0 se ci sei gia'.
  int mancantePer(int mesi) {
    final m = speseMensiliCent * mesi - liquidiCent;
    return m > 0 ? m : 0;
  }
}

/// Regola 50/30/20: delle entrate, al massimo il 50% per le necessita', il 30%
/// per i desideri, almeno il 20% messo da parte.
class Regola503020 {
  const Regola503020({
    required this.entrateCent,
    required this.necessitaCent,
    required this.desideriCent,
    required this.nonClassificateCent,
  });

  /// Medie mensili.
  final int entrateCent;

  /// Spese essenziali e importanti (casa, utenze, spesa, salute, trasporti...).
  final int necessitaCent;

  /// Spese discrezionali (svago, ristoranti, viaggi, shopping).
  final int desideriCent;

  /// Spese senza categoria o con categorie senza classificazione: contate nei desideri.
  final int nonClassificateCent;

  int get risparmioCent => entrateCent - necessitaCent - desideriCent - nonClassificateCent;
  double _quota(int v) => entrateCent <= 0 ? 0 : v / entrateCent;
  double get quotaNecessita => _quota(necessitaCent);
  double get quotaDesideri => _quota(desideriCent + nonClassificateCent);
  double get quotaRisparmio => _quota(risparmioCent);

  /// Quanto spendere al massimo (o mettere da parte almeno) secondo la regola.
  int get tettoNecessitaCent => (entrateCent * 0.5).round();
  int get tettoDesideriCent => (entrateCent * 0.3).round();
  int get minimoRisparmioCent => (entrateCent * 0.2).round();

  bool get rispettata => quotaNecessita <= 0.5 && quotaDesideri <= 0.3 && quotaRisparmio >= 0.2;

  /// Il consiglio piu' utile, in una frase.
  String get consiglio {
    if (entrateCent <= 0) return 'Servono le entrate di almeno un mese.';
    if (rispettata) return 'Rispetti la regola: le spese restano nei limiti e metti da parte almeno il 20%.';
    if (quotaRisparmio < 0.2 && quotaDesideri > 0.3) {
      return 'Tagliando ${formattaEuro(desideriCent + nonClassificateCent - tettoDesideriCent)} di desideri al '
          'mese arriveresti più vicino al 20% di risparmio.';
    }
    if (quotaNecessita > 0.5) {
      return 'Le necessità pesano più della metà delle entrate: guarda affitto, bollette e trasporti, '
          'le voci che si possono rinegoziare.';
    }
    if (quotaRisparmio >= 0.2) {
      // il risparmio e' a posto: sono i desideri a pesare piu' del 30%
      return 'Metti da parte il ${_percento(quotaRisparmio)} delle entrate, più del 20%: bene. '
          'I desideri pesano il ${_percento(quotaDesideri)}, sopra il 30%: va bene finché il risparmio regge.';
    }
    return 'Per arrivare al 20% di risparmio mancano '
        '${formattaEuro(minimoRisparmioCent - risparmioCent)} al mese.';
  }
}

/// Fin quando bastano i soldi se le entrate si fermassero oggi.
class Autonomia {
  const Autonomia({
    required this.liquidiCent,
    required this.speseMensiliCent,
    required this.necessitaMensiliCent,
    required this.oggi,
  });

  final int liquidiCent;

  /// Tutte le spese medie al mese (il tenore di vita di adesso).
  final int speseMensiliCent;

  /// Solo le spese necessarie (essenziali e importanti), tagliando il resto.
  final int necessitaMensiliCent;
  final DateTime oggi;

  double? _mesi(int spese) => spese <= 0 ? null : (liquidiCent < 0 ? 0 : liquidiCent) / spese;
  double? get mesi => _mesi(speseMensiliCent);
  double? get mesiSoloNecessita => _mesi(necessitaMensiliCent);

  DateTime? _fino(double? m) {
    if (m == null || m > 600) return null;
    final giorni = (m * 30.44).floor();
    return DateTime(oggi.year, oggi.month, oggi.day + giorni);
  }

  /// Giorno in cui finirebbero i soldi.
  DateTime? get finoAl => _fino(mesi);
  DateTime? get finoAlSoloNecessita => _fino(mesiSoloNecessita);
}

class SaluteFinanziaria {
  const SaluteFinanziaria({
    required this.indicatori,
    required this.fondo,
    required this.mesiAnalizzati,
    required this.entrateMensiliCent,
    required this.usciteMensiliCent,
    this.regola,
    this.autonomia,
    this.variabilitaEntrate,
  });

  final List<IndicatoreSalute> indicatori;
  final FondoEmergenza fondo;

  /// Quanto cambiano le entrate da un mese all'altro (deviazione standard
  /// diviso media degli ultimi mesi), null con meno di 3 mesi.
  final double? variabilitaEntrate;

  /// Regola 50/30/20 sugli ultimi mesi interi (null senza entrate).
  final Regola503020? regola;

  /// Fin quando bastano i soldi senza entrate (null senza spese).
  final Autonomia? autonomia;

  /// Mesi interi usati per le medie (gli ultimi, fino a 3).
  final int mesiAnalizzati;
  final int entrateMensiliCent;
  final int usciteMensiliCent;

  /// Senza almeno un mese con entrate il punteggio non ha senso.
  bool get datiSufficienti => mesiAnalizzati > 0 && entrateMensiliCent > 0;

  int get punteggio => indicatori.fold(0, (t, i) => t + i.punti);

  LivelloSalute get livello => punteggio >= 70
      ? LivelloSalute.buono
      : punteggio >= 45
          ? LivelloSalute.discreto
          : LivelloSalute.attenzione;

  /// "In salute", "Discreta", "Da migliorare".
  String get giudizio => switch (livello) {
        LivelloSalute.buono => 'In salute',
        LivelloSalute.discreto => 'Discreta',
        LivelloSalute.attenzione => 'Da migliorare',
      };
}

String _percento(double x) => '${(x * 100).round()}%';

String _mesi(double m) {
  final s = m.toStringAsFixed(1).replaceAll('.', ',');
  return '$s ${m >= 0.95 && m < 1.05 ? 'mese' : 'mesi'}';
}

/// Calcola la salute finanziaria dai dati dei consigli (ultimi 6 mesi interi,
/// saldi, scadenze). [debitiCent] e' quanto si deve (positivo): conti
/// "prestito" in negativo e rate ancora da pagare degli acquisti a rate.
SaluteFinanziaria calcolaSalute(DatiConsigli d, {int debitiCent = 0, FondoSuMisura? fondoSuMisura}) {
  final pieni = [
    for (final m in d.mesi)
      if (!m.vuoto) m,
  ];
  final ultimi = pieni.length > 3 ? pieni.sublist(pieni.length - 3) : pieni;
  final n = ultimi.length;
  // entrate di un mese normale: quelle del piano di risparmio, se le abbiamo,
  // cosi' salute e piano raccontano lo stesso mese
  final entrate = d.entrateAbitualiCent > 0
      ? d.entrateAbitualiCent
      : n == 0
          ? 0
          : ultimi.fold<int>(0, (t, m) => t + m.entrateCent) ~/ n;
  final uscite = n == 0 ? 0 : ultimi.fold<int>(0, (t, m) => t + m.usciteCent) ~/ n;

  // fondo emergenza: sulle spese essenziali degli ultimi 6 mesi, come nei consigli
  final sei = pieni.length > 6 ? pieni.sublist(pieni.length - 6) : pieni;
  final essenziali = sei.isEmpty ? 0 : sei.fold<int>(0, (t, m) => t + m.essenzialiCent) ~/ sei.length;
  final tutte = sei.isEmpty ? 0 : sei.fold<int>(0, (t, m) => t + m.usciteCent) ~/ sei.length;
  final fondo = FondoEmergenza(
    liquidiCent: (d.saldoCorrentiCent < 0 ? 0 : d.saldoCorrentiCent) + d.saldoRisparmiCent,
    speseMensiliCent: essenziali > 0 ? essenziali : tutte,
    soloEssenziali: essenziali > 0,
    mesiObiettivo: fondoSuMisura?.mesi ?? 6,
    suMisura: fondoSuMisura?.suMisura ?? false,
  );

  final indicatori = <IndicatoreSalute>[];

  // 1. tasso di risparmio
  final tasso = entrate <= 0 ? 0.0 : (entrate - uscite) / entrate;
  indicatori.add(
    IndicatoreSalute(
      chiave: 'risparmio',
      nome: 'Quanto risparmi',
      valore: entrate <= 0 ? '—' : _percento(tasso),
      livello: tasso >= 0.2
          ? LivelloSalute.buono
          : tasso >= 0.1
              ? LivelloSalute.discreto
              : LivelloSalute.attenzione,
      punti: tasso >= 0.2
          ? 25
          : tasso >= 0.1
              ? 17
              : tasso > 0
                  ? 8
                  : 0,
      massimo: 25,
      spiegazione: entrate <= 0
          ? 'Ancora nessuna entrata negli ultimi mesi.'
          : 'Di ${formattaEuro(entrate)} che entrano in un mese normale ne restano '
              '${formattaEuro(entrate - uscite)}. Un buon traguardo è almeno il 20%.',
    ),
  );

  // 2. fondo emergenza: su misura (da 3 a 9 mesi) se si conosce la situazione, se no 6 mesi
  final mesi = fondo.mesiCoperti;
  final obiettivo = fondo.mesiObiettivo;
  // "buono" da meta' dell'obiettivo (3 mesi su 6), mai sotto i 3 mesi se l'obiettivo e' piu' alto
  final buono = obiettivo <= 6 ? 3.0 : obiettivo / 2;
  indicatori.add(
    IndicatoreSalute(
      chiave: 'fondo',
      nome: 'Fondo emergenza',
      valore: fondo.speseMensiliCent <= 0 ? '—' : _mesi(mesi),
      livello: mesi >= buono
          ? LivelloSalute.buono
          : mesi >= 1
              ? LivelloSalute.discreto
              : LivelloSalute.attenzione,
      punti: (25 * (mesi >= obiettivo ? 1 : mesi / obiettivo)).round(),
      massimo: 25,
      spiegazione: fondo.speseMensiliCent <= 0
          ? 'Servono le spese di almeno un mese.'
          : 'I soldi sui conti coprono ${_mesi(mesi)} di '
              '${fondo.soloEssenziali ? 'spese essenziali' : 'spese'}. '
              '${fondo.suMisura ? (mesi >= obiettivo ? 'Sei oltre i $obiettivo mesi su misura per te.' : mesi >= buono ? 'Bene: per te l\'ideale sono $obiettivo mesi.' : 'Per i $obiettivo mesi su misura per te mancano ${formattaEuro(fondo.mancantePer(obiettivo))}.') : (mesi >= 6 ? 'Sei oltre i 6 mesi consigliati.' : mesi >= 3 ? 'Bene: l\'ideale è tra 3 e 6 mesi.' : 'Per 3 mesi mancano ${formattaEuro(fondo.mancantePer(3))}.')}',
    ),
  );

  // 3. peso delle spese fisse sulle entrate
  final fisse = d.ricorrenze
      .where((r) => r.importoCent < 0)
      .fold<int>(0, (t, r) => t - mensileEquivalenteCent(r.importoCent, r.frequenza));
  final peso = entrate <= 0 ? 0.0 : fisse / entrate;
  indicatori.add(
    IndicatoreSalute(
      chiave: 'fisse',
      nome: 'Spese fisse',
      valore: entrate <= 0 || fisse == 0 ? '—' : _percento(peso),
      livello: peso <= 0.5
          ? LivelloSalute.buono
          : peso <= 0.7
              ? LivelloSalute.discreto
              : LivelloSalute.attenzione,
      punti: peso <= 0.5
          ? 15
          : peso <= 0.7
              ? 8
              : 0,
      massimo: 15,
      spiegazione: fisse == 0
          ? 'Nessuna scadenza fissa salvata: aggiungi affitto, bollette e abbonamenti per un quadro completo.'
          : 'Affitto, bollette e abbonamenti valgono ${formattaEuro(fisse)} al mese'
              '${entrate > 0 ? ', il ${_percento(peso)} delle entrate' : ''}. Meglio restare sotto la metà.',
    ),
  );

  // 4. mesi in rosso
  final rossi = ultimi.where((m) => m.usciteCent > m.entrateCent).length;
  indicatori.add(
    IndicatoreSalute(
      chiave: 'rosso',
      nome: 'Mesi in rosso',
      valore: n == 0 ? '—' : '$rossi su $n',
      livello: rossi == 0
          ? LivelloSalute.buono
          : rossi == 1
              ? LivelloSalute.discreto
              : LivelloSalute.attenzione,
      punti: rossi == 0
          ? 10
          : rossi == 1
              ? 5
              : 0,
      massimo: 10,
      spiegazione: rossi == 0
          ? 'Negli ultimi mesi le entrate hanno sempre coperto le uscite.'
          : 'In $rossi ${rossi == 1 ? 'mese' : 'mesi'} su $n le uscite hanno superato le entrate.',
    ),
  );

  // 5. debiti rispetto alle entrate
  final mesiDiDebito = entrate <= 0 ? (debitiCent > 0 ? 99.0 : 0.0) : debitiCent / entrate;
  indicatori.add(
    IndicatoreSalute(
      chiave: 'debiti',
      nome: 'Debiti',
      valore: debitiCent <= 0 ? 'Nessuno' : formattaEuro(debitiCent),
      livello: debitiCent <= 0
          ? LivelloSalute.buono
          : mesiDiDebito <= 3
              ? LivelloSalute.discreto
              : LivelloSalute.attenzione,
      punti: debitiCent <= 0
          ? 10
          : mesiDiDebito <= 3
              ? 5
              : 0,
      massimo: 10,
      spiegazione: debitiCent <= 0
          ? 'Nessun prestito, acquisto a rate o debito.'
          : 'Prestiti, acquisti a rate e debiti valgono ${_mesi(mesiDiDebito)} di entrate.',
    ),
  );

  // 6. spese regolari: quanto ballano le uscite da un mese all'altro
  final usciteSei = [for (final m in sei) m.usciteCent];
  final mediaSei = usciteSei.isEmpty ? 0.0 : usciteSei.fold<int>(0, (t, v) => t + v) / usciteSei.length;
  final variabilita = usciteSei.length < 3 || mediaSei <= 0
      ? null
      : math.sqrt(
              usciteSei.fold<double>(0, (t, v) => t + (v - mediaSei) * (v - mediaSei)) / usciteSei.length) /
          mediaSei;
  indicatori.add(
    IndicatoreSalute(
      chiave: 'regolarita',
      nome: 'Spese regolari',
      valore: variabilita == null ? '—' : '±${_percento(variabilita)}',
      livello: variabilita == null || variabilita <= 0.15
          ? LivelloSalute.buono
          : variabilita <= 0.3
              ? LivelloSalute.discreto
              : LivelloSalute.attenzione,
      punti: variabilita == null || variabilita <= 0.15
          ? 10
          : variabilita <= 0.3
              ? 5
              : 0,
      massimo: 10,
      spiegazione: variabilita == null
          ? 'Servono almeno tre mesi interi per vedere quanto cambiano le uscite da un mese all\'altro.'
          : 'Negli ultimi ${usciteSei.length} mesi le uscite si sono scostate in media del '
              '${_percento(variabilita)} dalla media di ${formattaEuro(mediaSei.round())}. '
              '${variabilita <= 0.15 ? 'Mesi simili tra loro: facile fare piani.' : variabilita <= 0.3 ? 'Qualche mese pesa più degli altri: le spese annuali accantonate mese per mese aiutano.' : 'Mesi molto diversi tra loro: conviene accantonare le spese grandi un po\' per volta.'}',
    ),
  );

  // 7. le scadenze dei prossimi 30 giorni sono coperte dal saldo dei conti correnti
  final correnti = d.saldoCorrentiCent < 0 ? 0 : d.saldoCorrentiCent;
  final copertura = d.prossimeScadenzeCent <= 0 ? null : correnti / d.prossimeScadenzeCent;
  indicatori.add(
    IndicatoreSalute(
      chiave: 'copertura',
      nome: 'Prossime scadenze',
      valore: copertura == null ? 'Nessuna' : (copertura >= 1 ? 'Coperte' : _percento(copertura)),
      livello: copertura == null || copertura >= 1
          ? LivelloSalute.buono
          : copertura >= 0.5
              ? LivelloSalute.discreto
              : LivelloSalute.attenzione,
      punti: copertura == null || copertura >= 1
          ? 5
          : copertura >= 0.5
              ? 3
              : 0,
      massimo: 5,
      spiegazione: copertura == null
          ? 'Nessuna scadenza da pagare nei prossimi 30 giorni.'
          : copertura >= 1
              ? 'Sui conti correnti ci sono ${formattaEuro(correnti)}: bastano per i '
                  '${formattaEuro(d.prossimeScadenzeCent)} di scadenze dei prossimi 30 giorni.'
              : 'Nei prossimi 30 giorni arrivano ${formattaEuro(d.prossimeScadenzeCent)} di scadenze e sui conti '
                  'correnti ci sono ${formattaEuro(correnti)}: mancano ${formattaEuro(d.prossimeScadenzeCent - correnti)}.',
    ),
  );

  // regola 50/30/20 sugli stessi mesi del tasso di risparmio
  final necessita = n == 0 ? 0 : ultimi.fold<int>(0, (t, m) => t + m.essenzialiCent + m.importantiCent) ~/ n;
  final classificate = necessita > 0;
  final regola = entrate <= 0
      ? null
      : Regola503020(
          entrateCent: entrate,
          necessitaCent: necessita,
          desideriCent: classificate ? uscite - necessita : 0,
          nonClassificateCent: classificate ? 0 : uscite,
        );

  // autonomia: tenore di vita degli ultimi 6 mesi, e solo le necessita'
  final necessitaSei =
      sei.isEmpty ? 0 : sei.fold<int>(0, (t, m) => t + m.essenzialiCent + m.importantiCent) ~/ sei.length;
  final autonomia = tutte <= 0
      ? null
      : Autonomia(
          liquidiCent: fondo.liquidiCent,
          speseMensiliCent: tutte,
          necessitaMensiliCent: necessitaSei > 0 ? necessitaSei : tutte,
          oggi: d.oggi,
        );

  return SaluteFinanziaria(
    indicatori: indicatori,
    fondo: fondo,
    variabilitaEntrate: variabilitaEntrate([for (final m in pieni) m.entrateCent]),
    mesiAnalizzati: n,
    entrateMensiliCent: entrate,
    usciteMensiliCent: uscite,
    regola: regola,
    autonomia: autonomia,
  );
}
