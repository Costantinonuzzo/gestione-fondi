/// Interessi del conto deposito calcolati come la banca (regole del "Deposito
/// senza vincoli" Revolut): ogni giorno sul saldo di fine giornata, tasso lordo
/// diviso i giorni effettivi dell'anno, a scaglioni secondo il piano, ritenuta
/// del 26%, accredito il giorno dopo e solo da 0,01 € (sotto si accumulano).
library;

import 'giacenze.dart' show ritenutaInteressi;
import 'giorni.dart';

/// Piani Revolut: il tasso del conto deposito dipende dal piano.
enum PianoRevolut {
  standard('Standard'),
  plus('Plus'),
  premium('Premium'),
  metal('Metal'),
  ultra('Ultra');

  const PianoRevolut(this.nome);
  final String nome;

  static PianoRevolut? daNome(String? nome) {
    for (final p in values) {
      if (p.name == nome) return p;
    }
    return null;
  }
}

/// Data del foglio informativo da cui vengono i tassi di [scaglioniRevolut].
const tassiRevolutAggiornatiAl = '15 ottobre 2026';

/// Una fascia di saldo con il suo tasso lordo annuo (in percentuale).
/// [finoACent] null = tutto il resto.
class Scaglione {
  const Scaglione(this.finoACent, this.tassoLordo);
  final int? finoACent;
  final double tassoLordo;
}

/// Un tasso lordo nuovo (unico su tutto il saldo) dal giorno [dal] in poi:
/// la banca l'ha cambiato, e l'app se n'e' accorta dal saldo vero.
class CambioTasso {
  const CambioTasso(this.dal, this.tassoLordo);
  final DateTime dal;
  final double tassoLordo;
}

/// Tassi lordi del "Deposito senza vincoli" Revolut per piano (foglio
/// informativo del 15/10/2026). Conti cointestati: un tasso unico per piano.
/// Metal sopra i 100.000 € ha un secondo tasso non pubblicato: si usa lo stesso.
List<Scaglione> scaglioniRevolut(PianoRevolut piano, {bool cointestato = false}) {
  if (cointestato) {
    return [
      Scaglione(
          null,
          switch (piano) {
            PianoRevolut.standard || PianoRevolut.plus => 1.5,
            PianoRevolut.premium => 2.0,
            PianoRevolut.metal => 2.5,
            PianoRevolut.ultra => 2.75,
          }),
    ];
  }
  return switch (piano) {
    PianoRevolut.standard || PianoRevolut.plus => const [Scaglione(300000, 2.5), Scaglione(null, 1.0)],
    PianoRevolut.premium => const [Scaglione(600000, 2.5), Scaglione(null, 1.25)],
    PianoRevolut.metal => const [Scaglione(null, 2.5)],
    PianoRevolut.ultra => const [Scaglione(10000000, 2.75), Scaglione(null, 2.5)],
  };
}

/// Interesse lordo di un anno intero su [saldoCent], fascia per fascia
/// (in centesimi, con i decimali).
double lordoAnnuo(int saldoCent, List<Scaglione> scaglioni) {
  if (saldoCent <= 0) return 0;
  var resto = saldoCent;
  var da = 0;
  var lordo = 0.0;
  for (final s in scaglioni) {
    final ampiezza = s.finoACent == null ? resto : (s.finoACent! - da).clamp(0, resto);
    lordo += ampiezza * s.tassoLordo / 100;
    resto -= ampiezza;
    if (s.finoACent != null) da = s.finoACent!;
    if (resto <= 0) break;
  }
  return lordo;
}

/// Tasso medio lordo su [saldoCent] (come lo mostra la banca con piu' fasce).
double tassoMedio(int saldoCent, List<Scaglione> scaglioni) =>
    saldoCent <= 0 ? scaglioni.first.tassoLordo : lordoAnnuo(saldoCent, scaglioni) * 100 / saldoCent;

int giorniAnno(int anno) => giorniTra(DateTime(anno), DateTime(anno + 1));

/// Interessi accreditati in un mese.
class InteressiMese {
  const InteressiMese({
    required this.anno,
    required this.mese,
    required this.lordiCent,
    required this.ritenutaCent,
    required this.ultimoAccredito,
    required this.accrediti,
  });

  final int anno;
  final int mese;
  final int lordiCent;
  final int ritenutaCent;

  /// Giorno dell'ultimo accredito del mese.
  final DateTime ultimoAccredito;

  /// Giorni con un accredito.
  final int accrediti;

  int get nettiCent => lordiCent - ritenutaCent;
}

/// Interessi accreditati dal giorno [dal] (quello del saldo di partenza
/// [saldoInizialeCent]) fino a [oggi] compreso. Per ogni giorno D fino a ieri:
/// saldo di fine giornata = partenza + movimenti fino a D ([movimenti]:
/// somma per giorno, senza gli interessi) + interessi gia' accreditati; il
/// lordo di D (saldo x tasso / giorni dell'anno) si accredita il giorno dopo,
/// al netto della [ritenuta], quando arriva a 0,01 €.
List<InteressiMese> calcolaInteressiDeposito({
  required DateTime dal,
  required int saldoInizialeCent,
  required Map<DateTime, int> movimenti,
  required List<Scaglione> scaglioni,
  required DateTime oggi,
  double ritenuta = ritenutaInteressi,
  List<CambioTasso> cambi = const [],
}) {
  final inizio = soloGiorno(dal);
  final fine = soloGiorno(oggi);
  final perGiorno = <DateTime, int>{};
  movimenti.forEach((g, v) {
    final d = soloGiorno(g);
    perGiorno[d] = (perGiorno[d] ?? 0) + v;
  });

  final mesi = <(int, int), _Mese>{};
  final maturazione = _Maturazione(scaglioni, ritenuta, cambi);
  var saldo = saldoInizialeCent;
  var accreditoDomani = 0;
  for (var d = inizio; d.isBefore(fine); d = piuGiorni(d, 1)) {
    saldo += (perGiorno[d] ?? 0) + accreditoDomani;
    accreditoDomani = 0;
    final (lordo, tasse) = maturazione.giorno(d, saldo);
    if (lordo < 1) continue;
    accreditoDomani = lordo - tasse;
    final pagato = piuGiorni(d, 1);
    (mesi[(pagato.year, pagato.month)] ??= _Mese()).aggiungi(pagato, lordo, tasse);
  }
  return [
    for (final e in mesi.entries)
      InteressiMese(
        anno: e.key.$1,
        mese: e.key.$2,
        lordiCent: e.value.lordi,
        ritenutaCent: e.value.ritenuta,
        ultimoAccredito: e.value.ultimo!,
        accrediti: e.value.giorni,
      ),
  ];
}

/// Saldo di fine giornata del deposito per i [giorni] giorni dopo [dal] (il
/// primo valore e' [saldoCent], quello di [dal]) se non si versa e non si
/// preleva nulla: gli interessi si accreditano ogni giorno come in
/// [calcolaInteressiDeposito] e maturano a loro volta interessi.
List<int> saldiPrevistiDeposito({
  required DateTime dal,
  required int saldoCent,
  required List<Scaglione> scaglioni,
  int giorni = 365,
  double ritenuta = ritenutaInteressi,
  List<CambioTasso> cambi = const [],
}) {
  final inizio = soloGiorno(dal);
  final maturazione = _Maturazione(scaglioni, ritenuta, cambi);
  final saldi = <int>[];
  var saldo = saldoCent;
  var accredito = 0;
  for (var i = 0; i <= giorni; i++) {
    saldo += accredito;
    saldi.add(saldo);
    final (lordo, tasse) = maturazione.giorno(piuGiorni(inizio, i), saldo);
    accredito = lordo - tasse;
  }
  return saldi;
}

/// Interessi che maturano giorno per giorno: lordo e ritenuta da accreditare
/// il giorno dopo (0 finche' il lordo accumulato non arriva a 0,01 €).
class _Maturazione {
  _Maturazione(this.scaglioni, this.ritenuta, List<CambioTasso> cambi)
      : cambi = [...cambi]..sort((a, b) => a.dal.compareTo(b.dal));
  final List<Scaglione> scaglioni;
  final double ritenuta;
  final List<CambioTasso> cambi;
  var _lordo = 0.0;
  var _ritenuta = 0.0;

  List<Scaglione> _scaglioni(DateTime d) {
    for (final c in cambi.reversed) {
      if (!soloGiorno(c.dal).isAfter(d)) return [Scaglione(null, c.tassoLordo)];
    }
    return scaglioni;
  }

  (int lordo, int tasse) giorno(DateTime d, int saldo) {
    _lordo += lordoAnnuo(saldo, _scaglioni(d)) / giorniAnno(d.year);
    // sotto 0,01 € non si accredita nulla: si accumula per i giorni dopo
    final lordo = (_lordo + 1e-9).floor();
    if (lordo < 1) return (0, 0);
    _lordo -= lordo;
    _ritenuta += lordo * ritenuta;
    final tasse = (_ritenuta + 1e-9).floor();
    _ritenuta -= tasse;
    return (lordo, tasse);
  }
}

class _Mese {
  var lordi = 0;
  var ritenuta = 0;
  var giorni = 0;
  DateTime? ultimo;

  void aggiungi(DateTime giorno, int lordo, int tasse) {
    lordi += lordo;
    ritenuta += tasse;
    giorni++;
    ultimo = giorno;
  }
}

/// Com'e' andato il confronto tra gli interessi calcolati e il saldo vero.
enum EsitoTasso {
  /// Troppo pochi giorni o interessi per dire qualcosa.
  pocoTempo,

  /// Il saldo vero torna con gli interessi calcolati.
  inLinea,

  /// La differenza si spiega con un tasso diverso: [VerificaTasso.tassoStimato].
  tassoDiverso,

  /// Differenza troppo grande per essere il tasso: manca un movimento.
  nonSpiegabile,
}

class VerificaTasso {
  const VerificaTasso({
    required this.esito,
    required this.dal,
    required this.giorni,
    required this.interessiCalcolatiCent,
    required this.differenzaCent,
    required this.tassoLordo,
    this.tassoStimato,
  });

  final EsitoTasso esito;

  /// Inizio del periodo confrontato (saldo di partenza o ultimo allineamento).
  final DateTime dal;
  final int giorni;

  /// Interessi netti calcolati dall'app nel periodo.
  final int interessiCalcolatiCent;

  /// Saldo della banca meno saldo dell'app.
  final int differenzaCent;

  /// Tasso lordo usato dall'app (medio, con piu' fasce).
  final double tassoLordo;

  /// Tasso lordo che spiega il saldo vero, a passi di 0,05 (solo con [EsitoTasso.tassoDiverso]).
  final double? tassoStimato;

  /// Interessi netti veri del periodo (calcolati piu' la differenza).
  int get interessiVeriCent => interessiCalcolatiCent + differenzaCent;
}

/// Giorni minimi per stimare il tasso dal saldo vero.
const giorniMinimiVerificaTasso = 14;

/// Confronta gli interessi netti calcolati in [giorni] giorni con la
/// differenza tra il saldo della banca e quello dell'app. Gli interessi sono
/// proporzionali al tasso, quindi tasso vero = tasso x interessi veri /
/// interessi calcolati; se il risultato e' fuori misura (negativo, piu' del
/// doppio) la differenza viene da un movimento mancante, non dal tasso.
VerificaTasso verificaTasso({
  required DateTime dal,
  required int giorni,
  required int interessiCalcolatiCent,
  required int differenzaCent,
  required double tassoLordo,
}) {
  VerificaTasso esito(EsitoTasso e, [double? stimato]) => VerificaTasso(
        esito: e,
        dal: dal,
        giorni: giorni,
        interessiCalcolatiCent: interessiCalcolatiCent,
        differenzaCent: differenzaCent,
        tassoLordo: tassoLordo,
        tassoStimato: stimato,
      );
  // arrotondamenti dei centesimi giorno per giorno: qualche centesimo e' normale
  final tolleranza = (interessiCalcolatiCent * 0.02).round().clamp(3, 1 << 31);
  if (differenzaCent.abs() <= tolleranza) return esito(EsitoTasso.inLinea);
  final veri = interessiCalcolatiCent + differenzaCent;
  if (veri < 0 || veri > interessiCalcolatiCent * 2) {
    // da 1 € in su non e' il tasso: manca un versamento o un prelievo
    return esito(differenzaCent.abs() >= 100 ? EsitoTasso.nonSpiegabile : EsitoTasso.pocoTempo);
  }
  if (giorni < giorniMinimiVerificaTasso || interessiCalcolatiCent < 100) return esito(EsitoTasso.pocoTempo);
  final stimato = (tassoLordo * veri / interessiCalcolatiCent / 0.05).round() * 0.05;
  if ((stimato - tassoLordo).abs() < 0.025) return esito(EsitoTasso.inLinea);
  return esito(EsitoTasso.tassoDiverso, double.parse(stimato.toStringAsFixed(2)));
}
