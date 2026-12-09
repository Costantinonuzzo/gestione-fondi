/// Confronti tra periodi: il mese con lo stesso mese dell'anno scorso e con la
/// media degli ultimi 12 mesi, e il resoconto di un anno con quello prima.
library;

/// Chiave di un mese: "2026-12".
String chiaveMese(DateTime m) => '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}';

/// Entrate e uscite (positive) di un mese.
class TotaliAnalisi {
  const TotaliAnalisi(this.entrateCent, this.usciteCent, {this.accantonatoCent = 0});
  final int entrateCent;

  /// Spese vere, senza i soldi messi da parte.
  final int usciteCent;

  /// Versamenti verso risparmi e investimenti.
  final int accantonatoCent;
  int get risparmioCent => entrateCent - usciteCent;
}

/// Un valore con i suoi termini di paragone (null = nessun dato per confrontare).
class Confronto {
  const Confronto(this.attualeCent, {this.annoScorsoCent, this.mediaCent});

  final int attualeCent;
  final int? annoScorsoCent;
  final int? mediaCent;

  /// Variazione rispetto a [riferimento], come frazione (0,12 = +12%).
  static double? variazione(int attuale, int? riferimento) =>
      riferimento == null || riferimento == 0 ? null : (attuale - riferimento) / riferimento.abs();

  double? get suAnnoScorso => variazione(attualeCent, annoScorsoCent);
  double? get suMedia => variazione(attualeCent, mediaCent);

  /// Differenza dalla media (0 se la media non c'e').
  int get scartoMedia => mediaCent == null ? 0 : attualeCent - mediaCent!;
}

class ConfrontoCategoria {
  const ConfrontoCategoria(this.id, this.valore);
  final String id;
  final Confronto valore;
}

/// Il mese a confronto con lo stesso mese dell'anno scorso e con la media
/// degli ultimi 12 mesi che hanno movimenti (prima dell'app non contano).
class ConfrontoMese {
  const ConfrontoMese({
    required this.mese,
    required this.entrate,
    required this.uscite,
    required this.risparmio,
    required this.categorie,
    required this.mesiMedia,
  });

  final DateTime mese;
  final Confronto entrate;
  final Confronto uscite;
  final Confronto risparmio;

  /// Spesa per categoria, dalla piu' cresciuta rispetto alla media.
  final List<ConfrontoCategoria> categorie;

  /// Quanti mesi ci sono nella media (0 = nessuno).
  final int mesiMedia;
}

int? _media(Iterable<int> valori) {
  final l = valori.toList();
  if (l.isEmpty) return null;
  return (l.fold<int>(0, (t, v) => t + v) / l.length).round();
}

/// [totali] e [categorie] per chiave del mese ([chiaveMese]); i mesi senza
/// movimenti mancano da [totali]. Le categorie hanno la spesa netta positiva.
ConfrontoMese confrontaMese(
  DateTime mese, {
  required Map<String, TotaliAnalisi> totali,
  required Map<String, Map<String, int>> categorie,
}) {
  final m = DateTime(mese.year, mese.month);
  final chiave = chiaveMese(m);
  final scorso = chiaveMese(DateTime(m.year - 1, m.month));
  final precedenti = [
    for (var i = 1; i <= 12; i++)
      if (chiaveMese(DateTime(m.year, m.month - i)) case final k when totali.containsKey(k)) k,
  ];
  final attuale = totali[chiave] ?? const TotaliAnalisi(0, 0);
  final anno = totali[scorso];

  Confronto confronto(int Function(TotaliAnalisi t) valore) => Confronto(
        valore(attuale),
        annoScorsoCent: anno == null ? null : valore(anno),
        mediaCent: _media(precedenti.map((k) => valore(totali[k]!))),
      );

  final ids = {
    ...?categorie[chiave]?.keys,
    for (final k in precedenti) ...?categorie[k]?.keys,
  };
  final voci = [
    for (final id in ids)
      ConfrontoCategoria(
        id,
        Confronto(
          categorie[chiave]?[id] ?? 0,
          annoScorsoCent: anno == null ? null : categorie[scorso]?[id] ?? 0,
          mediaCent: _media(precedenti.map((k) => categorie[k]?[id] ?? 0)),
        ),
      ),
  ]..sort((a, b) {
      final s = b.valore.scartoMedia.compareTo(a.valore.scartoMedia);
      return s != 0 ? s : b.valore.attualeCent.compareTo(a.valore.attualeCent);
    });

  return ConfrontoMese(
    mese: m,
    entrate: confronto((t) => t.entrateCent),
    uscite: confronto((t) => t.usciteCent),
    risparmio: confronto((t) => t.risparmioCent),
    categorie: voci,
    mesiMedia: precedenti.length,
  );
}

/// Un anno intero, mese per mese, a confronto con l'anno prima.
class ResocontoAnno {
  const ResocontoAnno({
    required this.anno,
    required this.mesi,
    required this.entrate,
    required this.uscite,
    required this.risparmio,
    required this.categorie,
    this.meseCaro,
  });

  final int anno;

  /// I 12 mesi dell'anno, da gennaio (anche quelli vuoti).
  final List<(DateTime, TotaliAnalisi)> mesi;

  /// Totali dell'anno; [Confronto.annoScorsoCent] = anno prima, se ha movimenti.
  final Confronto entrate;
  final Confronto uscite;
  final Confronto risparmio;

  /// Spesa dell'anno per categoria, dalla piu' alta.
  final List<ConfrontoCategoria> categorie;

  /// Il mese con le uscite piu' alte.
  final DateTime? meseCaro;

  /// Quota delle entrate messa da parte (null senza entrate).
  double? get tassoRisparmio => entrate.attualeCent <= 0 ? null : risparmio.attualeCent / entrate.attualeCent;
}

ResocontoAnno resocontoAnno(
  int anno, {
  required Map<String, TotaliAnalisi> totali,
  required Map<String, Map<String, int>> categorie,
}) {
  List<String> chiavi(int a) => [for (var m = 1; m <= 12; m++) chiaveMese(DateTime(a, m))];
  final questo = chiavi(anno);
  final prima = chiavi(anno - 1);
  final primaConDati = prima.any(totali.containsKey);

  int somma(List<String> ks, int Function(TotaliAnalisi t) v) =>
      ks.fold<int>(0, (t, k) => t + (totali[k] == null ? 0 : v(totali[k]!)));
  Confronto confronto(int Function(TotaliAnalisi t) v) =>
      Confronto(somma(questo, v), annoScorsoCent: primaConDati ? somma(prima, v) : null);

  Map<String, int> perCategoria(List<String> ks) {
    final out = <String, int>{};
    for (final k in ks) {
      for (final e in (categorie[k] ?? const <String, int>{}).entries) {
        out.update(e.key, (v) => v + e.value, ifAbsent: () => e.value);
      }
    }
    return out;
  }

  final adesso = perCategoria(questo);
  final allora = perCategoria(prima);
  final voci = [
    for (final e in adesso.entries)
      ConfrontoCategoria(e.key, Confronto(e.value, annoScorsoCent: primaConDati ? allora[e.key] ?? 0 : null)),
  ]..sort((a, b) => b.valore.attualeCent.compareTo(a.valore.attualeCent));

  final mesi = [
    for (var m = 1; m <= 12; m++)
      (DateTime(anno, m), totali[chiaveMese(DateTime(anno, m))] ?? const TotaliAnalisi(0, 0)),
  ];
  DateTime? caro;
  var massimo = 0;
  for (final (m, t) in mesi) {
    if (t.usciteCent > massimo) {
      massimo = t.usciteCent;
      caro = m;
    }
  }

  return ResocontoAnno(
    anno: anno,
    mesi: mesi,
    entrate: confronto((t) => t.entrateCent),
    uscite: confronto((t) => t.usciteCent),
    risparmio: confronto((t) => t.risparmioCent),
    categorie: voci,
    meseCaro: caro,
  );
}

/// "+12%", "-3%", "=" (sotto l'1%).
String percentuale(double? v) {
  if (v == null) return '';
  final p = (v * 100).round();
  if (p == 0) return '=';
  return '${p > 0 ? '+' : ''}$p%';
}
