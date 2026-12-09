/// Giacenza media annua e saldo al 31 dicembre dei conti (per l'ISEE),
/// imposta di bollo e interessi dei conti deposito al netto delle tasse.
library;

import 'giorni.dart';

/// Imposta di bollo annua sui conti correnti delle persone fisiche, dovuta
/// quando la giacenza media annua dei conti presso la stessa banca supera
/// [sogliaBolloCent].
const bolloContoCorrenteCent = 3420;
const sogliaBolloCent = 500000;

/// Imposta di bollo sui conti deposito e sui prodotti finanziari: 0,20% l'anno.
const aliquotaBolloDeposito = 0.002;

/// Ritenuta sugli interessi dei conti correnti e deposito: 26%.
const ritenutaInteressi = 0.26;

/// Tipi di conto che si dichiarano nell'ISEE (depositi, conti, carte con IBAN,
/// wallet). Restano fuori contanti, buoni pasto, carte di credito, beni e prestiti.
const tipiContoIsee = {'corrente', 'salvadanaio', 'risparmio', 'carta_prepagata', 'wallet'};

/// Conti su cui la banca applica i 34,20 € sopra i 5.000 € di giacenza media.
const tipiBolloFisso = {'corrente', 'salvadanaio'};

/// Conti deposito: bollo proporzionale (0,20%) e interessi.
const tipiDeposito = {'risparmio'};

/// Anno delle giacenze che servono per l'ISEE presentato in [annoIsee]: la DSU
/// usa i redditi e i patrimoni del secondo anno precedente.
int annoGiacenzePerIsee(int annoIsee) => annoIsee - 2;

class GiacenzaAnno {
  const GiacenzaAnno({
    required this.anno,
    required this.giacenzaMediaCent,
    required this.saldoFineCent,
    required this.giorniNoti,
    required this.giorniPeriodo,
    this.datiDal,
    this.fino,
  });

  final int anno;

  /// Media dei saldi di fine giornata sui giorni noti del periodo.
  final int giacenzaMediaCent;

  /// Saldo al 31 dicembre (o all'ultimo giorno noto se l'anno non e' finito).
  final int? saldoFineCent;

  /// Giorni con il saldo noto e giorni del periodo considerato.
  final int giorniNoti;
  final int giorniPeriodo;

  /// Primo giorno con il saldo noto, se dopo il primo gennaio.
  final DateTime? datiDal;

  /// Ultimo giorno del periodo se l'anno non e' ancora finito.
  final DateTime? fino;

  /// L'anno e' finito e il saldo e' noto tutti i giorni.
  bool get completa => fino == null && giorniNoti == giorniPeriodo;
}

/// Giacenza dell'anno [anno] da una serie di saldi di fine giornata ([giorni] e
/// [saldi] allineati; null = saldo non noto). Si contano i giorni dal primo
/// gennaio al 31 dicembre, o fino a [oggi] se l'anno e' in corso. La media e'
/// sui giorni noti: se il conto e' stato aggiunto a meta' anno e' una stima.
GiacenzaAnno giacenzaAnno({
  required int anno,
  required List<DateTime> giorni,
  required List<int?> saldi,
  required DateTime oggi,
}) {
  final inizio = DateTime(anno);
  final fineAnno = DateTime(anno, 12, 31);
  final o = soloGiorno(oggi);
  final fine = o.isBefore(fineAnno) ? o : fineAnno;
  final periodo = fine.isBefore(inizio) ? 0 : giorniTra(inizio, fine) + 1;
  var somma = 0;
  var noti = 0;
  DateTime? primo;
  int? ultimo;
  for (var i = 0; i < giorni.length && i < saldi.length; i++) {
    final g = soloGiorno(giorni[i]);
    final s = saldi[i];
    if (s == null || g.isBefore(inizio) || g.isAfter(fine)) continue;
    somma += s;
    noti++;
    primo ??= g;
    ultimo = s;
  }
  return GiacenzaAnno(
    anno: anno,
    giacenzaMediaCent: noti == 0 ? 0 : (somma / noti).round(),
    saldoFineCent: ultimo,
    giorniNoti: noti,
    giorniPeriodo: periodo,
    datiDal: primo != null && primo != inizio ? primo : null,
    fino: fine == fineAnno ? null : fine,
  );
}

/// Imposta di bollo dell'anno per i conti correnti di una stessa banca: 34,20 €
/// se la somma delle giacenze medie supera 5.000 €, altrimenti nulla.
int bolloContiCorrenti(int giacenzaMediaBancaCent) =>
    giacenzaMediaBancaCent > sogliaBolloCent ? bolloContoCorrenteCent : 0;

/// Imposta di bollo dell'anno su un conto deposito: 0,20% della giacenza media.
int bolloDeposito(int giacenzaMediaCent) =>
    giacenzaMediaCent <= 0 ? 0 : (giacenzaMediaCent * aliquotaBolloDeposito).round();

/// Interessi di un conto deposito in un anno, dal tasso lordo e dal saldo.
class InteressiAnno {
  InteressiAnno._(this.lordiCent, this.ritenutaCent, this.bolloCent, this.saldoCent);

  /// [tassoLordo] annuo in percentuale (es. 2.5 per 2,5%). Con [conBollo] si
  /// toglie anche lo 0,20% di imposta di bollo.
  factory InteressiAnno({required int saldoCent, required double tassoLordo, bool conBollo = true}) {
    final saldo = saldoCent < 0 ? 0 : saldoCent;
    final lordi = (saldo * tassoLordo / 100).round();
    final ritenuta = (lordi * ritenutaInteressi).round();
    return InteressiAnno._(lordi, ritenuta, conBollo ? bolloDeposito(saldo) : 0, saldo);
  }

  final int lordiCent;
  final int ritenutaCent;
  final int bolloCent;
  final int saldoCent;

  int get nettiCent => lordiCent - ritenutaCent;

  /// Quanto resta davvero: interessi netti meno l'imposta di bollo.
  int get guadagnoCent => nettiCent - bolloCent;
  int get alMeseCent => (guadagnoCent / 12).round();

  /// Rendimento netto effettivo in percentuale (dopo ritenuta e bollo).
  double get rendimentoNetto => saldoCent == 0 ? 0 : guadagnoCent * 100 / saldoCent;
}

/// Tasso annuo effettivo (in percentuale) degli interessi ricevuti nel
/// periodo: interessi diviso giacenza media, riportato a un anno.
double? tassoEffettivo({required int interessiCent, required int giacenzaMediaCent, required int giorni}) {
  if (giacenzaMediaCent <= 0 || giorni <= 0 || interessiCent <= 0) return null;
  return interessiCent * 100 / giacenzaMediaCent * 365 / giorni;
}
