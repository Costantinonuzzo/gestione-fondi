/// Dallo stipendio lordo annuo (RAL) al netto in busta paga con le regole
/// IRPEF 2026 per i lavoratori dipendenti: contributi INPS a carico del
/// dipendente, scaglioni, detrazione per lavoro dipendente, taglio del cuneo
/// (somma non tassata fino a 20.000 € e ulteriore detrazione fino a 40.000 €),
/// trattamento integrativo, addizionali regionale e comunale. E' una stima:
/// la busta paga vera dipende dal contratto, dalla regione, dai familiari a
/// carico e dalle altre detrazioni.
library;

/// Anno delle regole usate.
const annoIrpef = 2026;

/// Scaglioni IRPEF dal 1° gennaio 2026 (legge di bilancio 2026): fino a
/// 28.000 € il 23%, da 28.000 a 50.000 € il 33% (era il 35%), oltre il 43%.
const scaglioniIrpef = <(int? finoACent, double aliquota)>[(2800000, 0.23), (5000000, 0.33), (null, 0.43)];

/// Contributi previdenziali a carico del dipendente (aliquota IVS ordinaria).
const aliquotaContributiDipendente = 0.0919;

/// Addizionale regionale piu' comunale "tipica", in percentuale sull'imponibile:
/// variano da regione a regione (da circa 1,2% a oltre 3%) e da comune a comune.
const addizionaliTipiche = 2.0;

/// Netto annuo e mensile di uno stipendio da dipendente, voce per voce.
class CalcoloNetto {
  const CalcoloNetto({
    required this.ralCent,
    required this.mensilita,
    required this.tempoDeterminato,
    required this.addizionali,
    required this.contributiCent,
    required this.imponibileCent,
    required this.irpefLordaCent,
    required this.detrazioneLavoroCent,
    required this.ulterioreDetrazioneCent,
    required this.bonusCent,
    required this.trattamentoIntegrativoCent,
    required this.addizionaliCent,
  });

  /// Retribuzione annua lorda.
  final int ralCent;

  /// Mensilita' in cui e' pagata (13 o 14).
  final int mensilita;
  final bool tempoDeterminato;

  /// Addizionali regionale e comunale usate (percentuale).
  final double addizionali;

  final int contributiCent;

  /// Reddito imponibile: lordo meno contributi.
  final int imponibileCent;
  final int irpefLordaCent;
  final int detrazioneLavoroCent;

  /// Ulteriore detrazione del taglio del cuneo (redditi tra 20.000 e 40.000 €).
  final int ulterioreDetrazioneCent;

  /// Somma non tassata del taglio del cuneo (redditi fino a 20.000 €).
  final int bonusCent;

  /// Trattamento integrativo (fino a 1.200 € l'anno, redditi fino a 28.000 €).
  final int trattamentoIntegrativoCent;
  final int addizionaliCent;

  /// IRPEF dovuta dopo le detrazioni (mai sotto zero).
  int get irpefNettaCent {
    final netta = irpefLordaCent - detrazioneLavoroCent - ulterioreDetrazioneCent;
    return netta > 0 ? netta : 0;
  }

  int get tasseCent => irpefNettaCent + addizionaliCent;

  /// Quanto arriva in un anno: lordo meno contributi e tasse, piu' bonus e trattamento integrativo.
  int get nettoAnnuoCent => ralCent - contributiCent - tasseCent + bonusCent + trattamentoIntegrativoCent;

  int get nettoMensileCent => nettoAnnuoCent ~/ mensilita;

  /// Quota del lordo che non arriva (contributi e tasse, tolti bonus e integrativo).
  double get trattenutaEffettiva => ralCent <= 0 ? 0 : (ralCent - nettoAnnuoCent) / ralCent;

  /// Aliquota dello scaglione in cui cade l'ultimo euro di imponibile.
  double get aliquotaMarginale => aliquotaScaglione(imponibileCent);
}

/// Aliquota IRPEF dello scaglione in cui cade [imponibileCent].
double aliquotaScaglione(int imponibileCent) {
  for (final (fino, aliquota) in scaglioniIrpef) {
    if (fino == null || imponibileCent <= fino) return aliquota;
  }
  return scaglioniIrpef.last.$2;
}

/// IRPEF lorda per scaglioni su [imponibileCent].
int irpefLorda(int imponibileCent) {
  if (imponibileCent <= 0) return 0;
  var imposta = 0.0;
  var da = 0;
  for (final (fino, aliquota) in scaglioniIrpef) {
    final a = fino == null ? imponibileCent : (fino < imponibileCent ? fino : imponibileCent);
    if (a > da) imposta += (a - da) * aliquota;
    if (fino == null || imponibileCent <= fino) break;
    da = fino;
  }
  return imposta.round();
}

/// Detrazione per redditi di lavoro dipendente (art. 13 TUIR) sul reddito
/// complessivo [redditoCent], per un anno intero di lavoro: 1.955 € fino a
/// 15.000 € (almeno 690 €, 1.380 € a tempo determinato), poi decrescente fino
/// a 50.000 €, con 65 € in piu' tra 25.000 e 35.000 €.
int detrazioneLavoroDipendente(int redditoCent, {bool tempoDeterminato = false}) {
  if (redditoCent <= 0) return 0;
  final r = redditoCent / 100;
  double d;
  if (r <= 15000) {
    d = 1955;
    final minimo = tempoDeterminato ? 1380.0 : 690.0;
    if (d < minimo) d = minimo;
  } else if (r <= 28000) {
    d = 1910 + 1190 * (28000 - r) / 13000;
  } else if (r <= 50000) {
    d = 1910 * (50000 - r) / 22000;
  } else {
    return 0;
  }
  if (r > 25000 && r <= 35000) d += 65;
  return (d * 100).round();
}

/// Ulteriore detrazione del taglio del cuneo fiscale: 1.000 € per redditi
/// oltre 20.000 e fino a 32.000 €, poi decrescente fino a zero a 40.000 €.
int ulterioreDetrazioneCuneo(int redditoCent) {
  final r = redditoCent / 100;
  if (r <= 20000 || r > 40000) return 0;
  if (r <= 32000) return 100000;
  return (1000 * (40000 - r) / 8000 * 100).round();
}

/// Somma non tassata del taglio del cuneo per redditi fino a 20.000 €: il
/// 7,1% del reddito fino a 8.500 €, il 5,3% fino a 15.000 €, il 4,8% fino a 20.000 €.
int bonusCuneo(int redditoCent) {
  if (redditoCent <= 0) return 0;
  final r = redditoCent / 100;
  final quota = r <= 8500
      ? 0.071
      : r <= 15000
          ? 0.053
          : r <= 20000
              ? 0.048
              : 0.0;
  return (redditoCent * quota).round();
}

/// Trattamento integrativo (ex bonus 100 €): 1.200 € fino a 15.000 € di
/// reddito se l'IRPEF lorda supera la detrazione per lavoro ridotta di 75 €;
/// tra 15.000 e 28.000 € la differenza tra detrazioni e IRPEF lorda (fino a
/// 1.200 €), se le detrazioni superano l'imposta. Qui si conta la sola
/// detrazione per lavoro dipendente.
int trattamentoIntegrativo(int redditoCent,
    {required int irpefLordaCent, required int detrazioneLavoroCent}) {
  final r = redditoCent / 100;
  if (r <= 0 || r > 28000) return 0;
  if (r <= 15000) return irpefLordaCent > detrazioneLavoroCent - 7500 ? 120000 : 0;
  final differenza = detrazioneLavoroCent - irpefLordaCent;
  if (differenza <= 0) return 0;
  return differenza < 120000 ? differenza : 120000;
}

/// Netto di un dipendente con retribuzione annua lorda [ralCent], pagata in
/// [mensilita] mensilita'. [addizionali] e' la somma di regionale e comunale
/// in percentuale; [aliquotaContributi] la quota INPS a carico del dipendente.
CalcoloNetto calcolaNettoDipendente(
  int ralCent, {
  int mensilita = 13,
  bool tempoDeterminato = false,
  double addizionali = addizionaliTipiche,
  double aliquotaContributi = aliquotaContributiDipendente,
}) {
  final ral = ralCent < 0 ? 0 : ralCent;
  final contributi = (ral * aliquotaContributi).round();
  final imponibile = ral - contributi;
  final lorda = irpefLorda(imponibile);
  final detrazione = detrazioneLavoroDipendente(imponibile, tempoDeterminato: tempoDeterminato);
  return CalcoloNetto(
    ralCent: ral,
    mensilita: mensilita,
    tempoDeterminato: tempoDeterminato,
    addizionali: addizionali,
    contributiCent: contributi,
    imponibileCent: imponibile,
    irpefLordaCent: lorda,
    detrazioneLavoroCent: detrazione,
    ulterioreDetrazioneCent: ulterioreDetrazioneCuneo(imponibile),
    bonusCent: bonusCuneo(imponibile),
    trattamentoIntegrativoCent: trattamentoIntegrativo(
      imponibile,
      irpefLordaCent: lorda,
      detrazioneLavoroCent: detrazione,
    ),
    addizionaliCent: (imponibile * addizionali / 100).round(),
  );
}

/// La RAL (all'euro) che da' almeno [nettoMensileCent] al mese: il netto
/// cresce col lordo, quindi si cerca per bisezione.
int lordoPerNetto(
  int nettoMensileCent, {
  int mensilita = 13,
  bool tempoDeterminato = false,
  double addizionali = addizionaliTipiche,
}) {
  if (nettoMensileCent <= 0) return 0;
  int netto(int ral) => calcolaNettoDipendente(
        ral,
        mensilita: mensilita,
        tempoDeterminato: tempoDeterminato,
        addizionali: addizionali,
      ).nettoMensileCent;
  var basso = 0;
  var alto = nettoMensileCent * mensilita * 3;
  while (netto(alto) < nettoMensileCent) {
    alto *= 2;
  }
  while (alto - basso > 100) {
    final mezzo = (basso + alto) ~/ 2;
    if (netto(mezzo) >= nettoMensileCent) {
      alto = mezzo;
    } else {
      basso = mezzo;
    }
  }
  return (alto / 100).ceil() * 100;
}
