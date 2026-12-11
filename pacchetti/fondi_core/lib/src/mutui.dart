/// Mutui e prestiti: piano di ammortamento alla francese (rata costante),
/// TAEG dai flussi di cassa, estinzione anticipata e peso della rata sulle
/// entrate. Tutti gli importi sono in centesimi, i tassi annui in percentuale.
library;

import 'dart:math' as math;

import 'giacenze.dart' show ritenutaInteressi;

/// Rata mensile costante per [capitaleCent] al [tassoAnnuo] % su [mesi] mesi.
int rataFrancese(int capitaleCent, double tassoAnnuo, int mesi) {
  if (mesi <= 0) throw ArgumentError.value(mesi, 'mesi', 'almeno 1');
  if (capitaleCent <= 0) return 0;
  final i = tassoAnnuo / 1200;
  if (i == 0) return (capitaleCent / mesi).round();
  return (capitaleCent * i / (1 - math.pow(1 + i, -mesi))).round();
}

/// Mesi che servono a estinguere [residuoCent] pagando [rataCent] al mese al
/// [tassoAnnuo] %. Null se la rata non copre nemmeno gli interessi.
int? mesiPerEstinguere(int residuoCent, double tassoAnnuo, int rataCent) {
  if (residuoCent <= 0) return 0;
  if (rataCent <= 0) return null;
  final i = tassoAnnuo / 1200;
  if (i == 0) return (residuoCent / rataCent).ceil();
  final interessi = residuoCent * i;
  if (rataCent <= interessi) return null;
  return (-math.log(1 - interessi / rataCent) / math.log(1 + i) - 1e-9).ceil();
}

/// Quanto si puo' chiedere in prestito perche' la rata sia il [quota] % di
/// [entrateMensiliCent], al [tassoAnnuo] % per [mesi] mesi.
int capitaleSostenibile(int entrateMensiliCent, double tassoAnnuo, int mesi,
    {double quota = quotaRataPrudente}) {
  if (entrateMensiliCent <= 0 || mesi <= 0) return 0;
  final rata = entrateMensiliCent * quota / 100;
  final i = tassoAnnuo / 1200;
  if (i == 0) return (rata * mesi).round();
  return (rata * (1 - math.pow(1 + i, -mesi)) / i).round();
}

/// Sotto questa quota delle entrate la rata e' leggera; oltre [quotaRataMassima]
/// le banche di solito non concedono il prestito.
const quotaRataPrudente = 30.0;
const quotaRataMassima = 35.0;

enum LivelloRata {
  leggera('Leggera'),
  pesante('Pesante'),
  eccessiva('Eccessiva');

  const LivelloRata(this.nome);
  final String nome;
}

/// Peso della rata sulle entrate di un mese, in percentuale; null senza entrate.
double? quotaRata(int rataCent, int entrateMensiliCent) =>
    entrateMensiliCent <= 0 ? null : rataCent / entrateMensiliCent * 100;

LivelloRata livelloRata(double quota) => quota <= quotaRataPrudente
    ? LivelloRata.leggera
    : quota <= quotaRataMassima
        ? LivelloRata.pesante
        : LivelloRata.eccessiva;

/// Una rata del piano: quanto va in interessi, quanto abbatte il debito e
/// quanto resta da restituire dopo averla pagata.
class RigaAmmortamento {
  const RigaAmmortamento({
    required this.numero,
    required this.data,
    required this.rataCent,
    required this.interessiCent,
    required this.capitaleCent,
    required this.residuoCent,
  });

  /// Da 1.
  final int numero;
  final DateTime data;
  final int rataCent;
  final int interessiCent;
  final int capitaleCent;

  /// Debito che resta dopo questa rata.
  final int residuoCent;
}

/// Interessi e capitale pagati in un anno civile, e debito a fine anno.
class AnnoAmmortamento {
  const AnnoAmmortamento({
    required this.anno,
    required this.rateCent,
    required this.interessiCent,
    required this.capitaleCent,
    required this.residuoCent,
  });
  final int anno;
  final int rateCent;
  final int interessiCent;
  final int capitaleCent;
  final int residuoCent;
}

class PianoAmmortamento {
  const PianoAmmortamento({required this.capitaleCent, required this.tassoAnnuo, required this.righe});

  final int capitaleCent;
  final double tassoAnnuo;
  final List<RigaAmmortamento> righe;

  int get mesi => righe.length;

  /// La rata normale (l'ultima puo' essere diversa per chiudere il conto).
  int get rataCent => righe.isEmpty ? 0 : righe.first.rataCent;
  int get interessiCent => righe.fold(0, (t, r) => t + r.interessiCent);
  int get totaleCent => righe.fold(0, (t, r) => t + r.rataCent);
  DateTime? get inizio => righe.firstOrNull?.data;
  DateTime? get fine => righe.lastOrNull?.data;

  /// Rate con data fino a [giorno] compreso.
  Iterable<RigaAmmortamento> pagateAl(DateTime giorno) => righe.where((r) => !r.data.isAfter(_g(giorno)));

  /// Rate dopo [giorno].
  Iterable<RigaAmmortamento> dopo(DateTime giorno) => righe.where((r) => r.data.isAfter(_g(giorno)));

  /// Debito che resta dopo le rate scadute fino a [giorno].
  int residuoAl(DateTime giorno) => pagateAl(giorno).lastOrNull?.residuoCent ?? capitaleCent;

  /// La prima rata dopo [giorno], null se il piano e' finito.
  RigaAmmortamento? prossima(DateTime giorno) => dopo(giorno).firstOrNull;

  /// Interessi ancora da pagare dopo [giorno].
  int interessiDopo(DateTime giorno) => dopo(giorno).fold(0, (t, r) => t + r.interessiCent);

  /// Quanto interessi e capitale si pagano in ogni anno civile del piano.
  List<AnnoAmmortamento> perAnno() {
    final anni = <int, List<RigaAmmortamento>>{};
    for (final r in righe) {
      (anni[r.data.year] ??= []).add(r);
    }
    return [
      for (final MapEntry(key: anno, value: righe) in anni.entries)
        AnnoAmmortamento(
          anno: anno,
          rateCent: righe.fold(0, (t, r) => t + r.rataCent),
          interessiCent: righe.fold(0, (t, r) => t + r.interessiCent),
          capitaleCent: righe.fold(0, (t, r) => t + r.capitaleCent),
          residuoCent: righe.last.residuoCent,
        ),
    ];
  }
}

/// Piano alla francese per [capitaleCent] al [tassoAnnuo] % con la prima rata
/// il [primaRata] e le altre lo stesso giorno dei mesi seguenti. Si da' la
/// durata in [mesi] (la rata e' quella teorica, o [rataCent] se il contratto
/// ne fissa una diversa) oppure solo la [rataCent] (i mesi vengono di
/// conseguenza). L'ultima rata chiude il debito al centesimo.
PianoAmmortamento pianoAmmortamento({
  required int capitaleCent,
  required double tassoAnnuo,
  required DateTime primaRata,
  int? mesi,
  int? rataCent,
}) {
  if (mesi == null && rataCent == null) throw ArgumentError('servono i mesi o la rata');
  if (capitaleCent <= 0) {
    return PianoAmmortamento(capitaleCent: capitaleCent, tassoAnnuo: tassoAnnuo, righe: const []);
  }
  final n = mesi ?? mesiPerEstinguere(capitaleCent, tassoAnnuo, rataCent!);
  if (n == null) throw ArgumentError.value(rataCent, 'rataCent', 'non copre gli interessi');
  final rata = rataCent ?? rataFrancese(capitaleCent, tassoAnnuo, n);
  final i = tassoAnnuo / 1200;
  final righe = <RigaAmmortamento>[];
  var residuo = capitaleCent;
  for (var k = 1; k <= n && residuo > 0; k++) {
    final interessi = (residuo * i).round();
    final ultima = k == n || residuo + interessi <= rata;
    final capitale = ultima ? residuo : rata - interessi;
    residuo -= capitale;
    righe.add(
      RigaAmmortamento(
        numero: k,
        data: _stessoGiorno(primaRata, k - 1),
        rataCent: capitale + interessi,
        interessiCent: interessi,
        capitaleCent: capitale,
        residuoCent: residuo,
      ),
    );
  }
  return PianoAmmortamento(capitaleCent: capitaleCent, tassoAnnuo: tassoAnnuo, righe: righe);
}

/// Un incasso (positivo) o un pagamento (negativo) in una data.
class Flusso {
  const Flusso(this.data, this.importoCent);
  final DateTime data;
  final int importoCent;
}

/// Tasso annuo effettivo globale, in percentuale: il tasso che azzera il
/// valore attuale dei [flussi], contando i giorni su 365 come la direttiva
/// sul credito ai consumatori. Null se i flussi sono tutti dello stesso segno.
double? taegDaFlussi(List<Flusso> flussi) {
  if (flussi.isEmpty) return null;
  if (!flussi.any((f) => f.importoCent > 0) || !flussi.any((f) => f.importoCent < 0)) return null;
  final primo = flussi.map((f) => _g(f.data)).reduce((a, b) => a.isBefore(b) ? a : b);
  double valore(double x) {
    var v = 0.0;
    for (final f in flussi) {
      final anni = _g(f.data).difference(primo).inDays / 365;
      v += f.importoCent / math.pow(1 + x, anni);
    }
    return v;
  }

  var basso = -0.99, alto = 10.0;
  var vb = valore(basso);
  if (vb.sign == valore(alto).sign) return null;
  for (var k = 0; k < 200; k++) {
    final m = (basso + alto) / 2;
    final vm = valore(m);
    if (vm.abs() < 1e-7) return m * 100;
    if (vm.sign == vb.sign) {
      basso = m;
      vb = vm;
    } else {
      alto = m;
    }
    if (alto - basso < 1e-12) break;
  }
  return (basso + alto) / 2 * 100;
}

/// TAEG di un prestito dal suo [piano]: il capitale arriva il giorno di
/// [erogazione] tolte le [speseInizialiCent] (istruttoria, perizia); a ogni
/// rata si aggiungono le [speseMensiliCent] (incasso rata, assicurazione).
double? taegPrestito(
  PianoAmmortamento piano, {
  required DateTime erogazione,
  int speseInizialiCent = 0,
  int speseMensiliCent = 0,
}) =>
    taegDaFlussi([
      Flusso(erogazione, piano.capitaleCent - speseInizialiCent),
      for (final r in piano.righe) Flusso(r.data, -(r.rataCent + speseMensiliCent)),
    ]);

/// TAEG effettivo dalle rate pagate davvero: [erogatoCent] ricevuto il
/// giorno di [erogazione], i [pagamenti] fatti (importi positivi) e il
/// [residuoCent] che resta oggi, contato come se si chiudesse il conto il
/// giorno di [oggi]. Null con meno di due pagamenti.
double? taegDaiPagamenti({
  required int erogatoCent,
  required DateTime erogazione,
  required List<(DateTime, int)> pagamenti,
  required int residuoCent,
  required DateTime oggi,
}) {
  if (pagamenti.length < 2) return null;
  return taegDaFlussi([
    Flusso(erogazione, erogatoCent),
    for (final (data, importo) in pagamenti) Flusso(data, -importo.abs()),
    if (residuoCent > 0) Flusso(oggi, -residuoCent),
  ]);
}

/// Cosa succede versando un extra sul capitale oggi e tenendo la stessa rata.
class Estinzione {
  const Estinzione({
    required this.versatoCent,
    required this.penaleCent,
    required this.interessiRisparmiatiCent,
    required this.mesiInMeno,
    required this.nuovaFine,
    required this.rendimentoDepositoCent,
    required this.totale,
  });

  /// Quanto si versa in piu' (al massimo il debito residuo).
  final int versatoCent;

  /// Penale per l'estinzione anticipata su quanto versato.
  final int penaleCent;

  /// Interessi che non si pagheranno piu'.
  final int interessiRisparmiatiCent;
  final int mesiInMeno;

  /// Data dell'ultima rata dopo il versamento, null se il debito e' chiuso.
  final DateTime? nuovaFine;

  /// Quanto avrebbero reso gli stessi soldi, al netto della ritenuta, in un
  /// conto deposito fino alla fine originaria del piano.
  final int rendimentoDepositoCent;

  /// Il debito si chiude del tutto.
  final bool totale;

  /// Risparmio netto rispetto a lasciare i soldi sul deposito.
  int get guadagnoCent => interessiRisparmiatiCent - penaleCent - rendimentoDepositoCent;
  bool get conviene => guadagnoCent > 0;
}

/// Effetto di versare [extraCent] sul capitale il giorno di [oggi], tenendo
/// la rata di prima: il piano si accorcia. Si confronta con il tenere quei
/// soldi in un deposito al [tassoDepositoLordo] % (ritenuta [ritenuta]) fino
/// alla fine originaria. [penalePercento] e' la penale sul capitale estinto
/// (zero per i mutui prima casa dal 2007, al massimo 1% per i prestiti).
Estinzione estinzioneAnticipata(
  PianoAmmortamento piano, {
  required DateTime oggi,
  required int extraCent,
  double penalePercento = 0,
  double tassoDepositoLordo = 0,
  double ritenuta = ritenutaInteressi,
}) {
  final residuo = piano.residuoAl(oggi);
  final rimaste = piano.dopo(oggi).toList();
  final versato = math.min(math.max(extraCent, 0), residuo);
  final interessiPrima = piano.interessiDopo(oggi);
  final penale = (versato * penalePercento / 100).round();
  final tassoNetto = tassoDepositoLordo * (1 - ritenuta) / 100;
  final mesiOriginari = rimaste.length;
  final deposito = (versato * (math.pow(1 + tassoNetto / 12, mesiOriginari) - 1)).round();
  if (versato >= residuo || rimaste.isEmpty) {
    return Estinzione(
      versatoCent: versato,
      penaleCent: penale,
      interessiRisparmiatiCent: interessiPrima,
      mesiInMeno: mesiOriginari,
      nuovaFine: null,
      rendimentoDepositoCent: deposito,
      totale: true,
    );
  }
  final nuovo = pianoAmmortamento(
    capitaleCent: residuo - versato,
    tassoAnnuo: piano.tassoAnnuo,
    primaRata: rimaste.first.data,
    rataCent: piano.rataCent,
  );
  return Estinzione(
    versatoCent: versato,
    penaleCent: penale,
    interessiRisparmiatiCent: interessiPrima - nuovo.interessiCent,
    mesiInMeno: mesiOriginari - nuovo.mesi,
    nuovaFine: nuovo.fine,
    rendimentoDepositoCent: deposito,
    totale: false,
  );
}

DateTime _g(DateTime d) => DateTime(d.year, d.month, d.day);

/// Lo stesso giorno del mese [mesiDopo] mesi dopo [d], fermandosi all'ultimo
/// giorno quando il mese e' piu' corto (31 gennaio -> 28 febbraio).
/// Lo stesso giorno di [d] spostato di [mesi] mesi (anche indietro), fermandosi
/// all'ultimo giorno se il mese di arrivo e' piu' corto: 31 gennaio + 1 = 28 febbraio,
/// mai "3 marzo" come farebbe DateTime da solo.
DateTime giornoDopoMesi(DateTime d, int mesi) {
  final primo = DateTime(d.year, d.month + mesi, 1);
  final ultimo = DateTime(primo.year, primo.month + 1, 0).day;
  return DateTime(primo.year, primo.month, math.min(d.day, ultimo));
}

DateTime _stessoGiorno(DateTime d, int mesiDopo) => giornoDopoMesi(d, mesiDopo);
