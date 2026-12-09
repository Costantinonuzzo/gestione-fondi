/// "Il tuo anno" in breve: i numeri dell'anno da raccontare a fine dicembre.
/// Quanto e' entrato e uscito, quanto e' rimasto, il mese migliore e quello
/// piu' caro, la spesa piu' grande, il negozio preferito, i giorni senza
/// spese, le categorie cresciute e calate, gli abbonamenti, il patrimonio e
/// cosa succede l'anno dopo allo stesso ritmo.
library;

import 'analisi.dart';
import 'consigli.dart' show testoNegozio;
import 'giorni.dart';

/// Una spesa dell'anno (importo positivo).
class SpesaAnno {
  const SpesaAnno(
      {required this.data, required this.importoCent, required this.descrizione, this.categoryId});
  final DateTime data;
  final int importoCent;
  final String descrizione;
  final String? categoryId;
}

class DatiAnnoInBreve {
  const DatiAnnoInBreve({
    required this.resoconto,
    required this.oggi,
    required this.spese,
    this.abbonamentiCent = 0,
    this.patrimonioInizioCent,
    this.patrimonioFineCent,
    this.obiettiviRaggiunti = const [],
  });

  /// Totali e categorie dell'anno a confronto con quello prima.
  final ResocontoAnno resoconto;
  final DateTime oggi;
  final List<SpesaAnno> spese;

  /// Pagato nell'anno per gli abbonamenti.
  final int abbonamentiCent;
  final int? patrimonioInizioCent;
  final int? patrimonioFineCent;
  final List<String> obiettiviRaggiunti;
}

/// Un negozio con quante volte ci sei andato e quanto hai speso.
class NegozioAnno {
  const NegozioAnno(this.nome, this.volte, this.totaleCent);
  final String nome;
  final int volte;
  final int totaleCent;
}

class AnnoInBreve {
  const AnnoInBreve({
    required this.dati,
    required this.giorniContati,
    required this.giorniSenzaSpese,
    required this.mesiConDati,
    this.meseMigliore,
    this.spesaPiuGrande,
    this.negozioPreferito,
    this.negozioPiuCaro,
    this.categoriaSu,
    this.categoriaGiu,
  });

  final DatiAnnoInBreve dati;
  ResocontoAnno get resoconto => dati.resoconto;
  int get anno => resoconto.anno;

  /// Giorni dell'anno passati (fino a oggi) e quelli senza nemmeno una spesa.
  final int giorniContati;
  final int giorniSenzaSpese;
  final int mesiConDati;

  /// Il mese in cui e' rimasto di piu' (entrate meno uscite).
  final (DateTime, int)? meseMigliore;
  final SpesaAnno? spesaPiuGrande;

  /// Dove sei andato piu' spesso (almeno 3 volte) e dove hai speso di piu'.
  final NegozioAnno? negozioPreferito;
  final NegozioAnno? negozioPiuCaro;

  /// Categoria cresciuta e calata di piu' rispetto all'anno prima (almeno 50 €).
  final (String, int)? categoriaSu;
  final (String, int)? categoriaGiu;

  bool get vuoto => mesiConDati == 0;

  /// Rimasto in media al mese, e allo stesso ritmo nei 12 mesi dopo. Il mese in
  /// corso conta solo dopo che sono arrivate le entrate: prima ha solo le spese.
  int get risparmioMensileCent {
    final o = dati.oggi;
    final mesi = [
      for (final (m, t) in resoconto.mesi)
        if ((t.entrateCent != 0 || t.usciteCent != 0) &&
            !(m.year == o.year && m.month == o.month && t.entrateCent == 0))
          t.risparmioCent,
    ];
    return mesi.isEmpty ? 0 : mesi.fold<int>(0, (a, b) => a + b) ~/ mesi.length;
  }

  int get prossimoAnnoCent => risparmioMensileCent * 12;

  int? get variazionePatrimonioCent => dati.patrimonioInizioCent == null || dati.patrimonioFineCent == null
      ? null
      : dati.patrimonioFineCent! - dati.patrimonioInizioCent!;
}

AnnoInBreve calcolaAnnoInBreve(DatiAnnoInBreve d) {
  final r = d.resoconto;
  final anno = r.anno;
  final mesiConDati = r.mesi.where((m) => m.$2.entrateCent != 0 || m.$2.usciteCent != 0).length;

  (DateTime, int)? migliore;
  for (final (m, t) in r.mesi) {
    if (t.entrateCent == 0 && t.usciteCent == 0) continue;
    if (migliore == null || t.risparmioCent > migliore.$2) migliore = (m, t.risparmioCent);
  }

  final spese = [
    for (final s in d.spese)
      if (s.data.year == anno && s.importoCent > 0) s,
  ];
  SpesaAnno? grande;
  for (final s in spese) {
    if (grande == null || s.importoCent > grande.importoCent) grande = s;
  }

  // giorni senza spese dal primo giorno con movimenti (o dal 1° gennaio) a oggi
  final inizio = DateTime(anno);
  final fineAnno = DateTime(anno, 12, 31);
  final oggi = DateTime(d.oggi.year, d.oggi.month, d.oggi.day);
  final fine = oggi.isBefore(fineAnno) ? oggi : fineAnno;
  final primoMese = r.mesi.where((m) => m.$2.entrateCent != 0 || m.$2.usciteCent != 0).firstOrNull?.$1;
  final dal = primoMese ?? inizio;
  final conSpese = {
    for (final s in spese)
      if (!s.data.isBefore(dal)) DateTime(s.data.year, s.data.month, s.data.day),
  };
  final contati = fine.isBefore(dal) ? 0 : giorniTra(dal, fine) + 1;

  final negozi = <String, (int, int)>{};
  for (final s in spese) {
    final n = testoNegozio(s.descrizione);
    if (n.isEmpty) continue;
    final (v, t) = negozi[n] ?? (0, 0);
    negozi[n] = (v + 1, t + s.importoCent);
  }
  NegozioAnno? preferito, caro;
  for (final e in negozi.entries) {
    final (v, t) = e.value;
    if (v >= 3 &&
        (preferito == null || v > preferito.volte || (v == preferito.volte && t > preferito.totaleCent))) {
      preferito = NegozioAnno(e.key, v, t);
    }
    if (caro == null || t > caro.totaleCent) caro = NegozioAnno(e.key, v, t);
  }

  (String, int)? su, giu;
  for (final c in r.categorie) {
    final prima = c.valore.annoScorsoCent;
    if (prima == null) continue;
    final delta = c.valore.attualeCent - prima;
    if (delta >= 5000 && (su == null || delta > su.$2)) su = (c.id, delta);
    if (delta <= -5000 && (giu == null || delta < giu.$2)) giu = (c.id, delta);
  }

  return AnnoInBreve(
    dati: d,
    giorniContati: contati,
    giorniSenzaSpese: contati - conSpese.where((g) => !g.isAfter(fine)).length,
    mesiConDati: mesiConDati,
    meseMigliore: migliore,
    spesaPiuGrande: grande,
    negozioPreferito: preferito,
    negozioPiuCaro: caro,
    categoriaSu: su,
    categoriaGiu: giu,
  );
}

/// Da quale anno parlare oggi: dicembre e' gia' l'anno in corso, a gennaio
/// quello appena finito; negli altri mesi niente (null).
int? annoDaRaccontare(DateTime oggi) => switch (oggi.month) {
      12 => oggi.year,
      1 => oggi.year - 1,
      _ => null,
    };
