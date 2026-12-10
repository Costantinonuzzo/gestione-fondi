/// Stagionalita' delle spese: quanto si spende di solito in ogni mese
/// dell'anno (riscaldamento d'inverno, viaggi d'estate, regali a dicembre),
/// per avvisare prima dei mesi cari e correggere la previsione.
library;

import 'ricorrenze.dart' show nomeMese;

/// Un mese e' caro se le sue uscite superano la media di un mese del 15% e
/// di almeno 50 €; leggero se stanno sotto del 15% e di almeno 50 €.
const scostamentoStagionale = 0.15;
const scostamentoMinimoCent = 5000;

/// Una categoria che in quel mese dell'anno pesa piu' del solito.
class CategoriaStagionale {
  const CategoriaStagionale(this.id, this.extraCent);
  final String id;

  /// Quanto si spende in piu' della media mensile della categoria.
  final int extraCent;
}

/// Com'e' di solito un mese dell'anno (1-12).
class MeseTipo {
  const MeseTipo({
    required this.mese,
    required this.mediaCent,
    required this.osservazioni,
    required this.mediaAnnuaCent,
    this.categorie = const [],
  });

  final int mese;

  /// Uscite medie di questo mese dell'anno (la media di tutti i mesi se non
  /// e' mai stato osservato).
  final int mediaCent;

  /// Quante volte il mese e' stato visto.
  final int osservazioni;

  /// Uscite medie di un mese qualunque.
  final int mediaAnnuaCent;

  /// Le categorie che spiegano di piu' lo scarto, dalla piu' grande (al massimo 3).
  final List<CategoriaStagionale> categorie;

  String get nome => nomeMese(mese);
  int get extraCent => mediaCent - mediaAnnuaCent;

  /// 1 = un mese normale, 1,3 = il 30% in piu'.
  double get indice => mediaAnnuaCent <= 0 ? 1 : mediaCent / mediaAnnuaCent;
  bool get caro =>
      osservazioni > 0 && indice >= 1 + scostamentoStagionale && extraCent >= scostamentoMinimoCent;
  bool get leggero =>
      osservazioni > 0 && indice <= 1 - scostamentoStagionale && -extraCent >= scostamentoMinimoCent;
}

class Stagionalita {
  const Stagionalita({required this.mesi, required this.mediaMensileCent, required this.mesiOsservati});

  /// I dodici mesi, da gennaio a dicembre.
  final List<MeseTipo> mesi;
  final int mediaMensileCent;

  /// Mesi con spese usati per il calcolo.
  final int mesiOsservati;

  /// Ogni mese dell'anno e' stato visto almeno due volte.
  bool get affidabile => mesiOsservati >= 24;

  MeseTipo perMese(int mese) => mesi[mese - 1];

  /// Mesi cari, dal piu' caro.
  List<MeseTipo> get cari => [
        for (final m in mesi)
          if (m.caro) m
      ]..sort((a, b) => b.extraCent.compareTo(a.extraCent));

  /// Mesi leggeri, dal piu' leggero.
  List<MeseTipo> get leggeri => [
        for (final m in mesi)
          if (m.leggero) m
      ]..sort((a, b) => a.extraCent.compareTo(b.extraCent));

  /// Di quanto correggere la spesa giornaliera "recente" (la media dei
  /// [finestraMesi] mesi prima di [mese]) per prevedere il mese [mese]: il suo
  /// indice diviso l'indice medio della finestra, fra 0,5 e 2. Vale 1 quando
  /// il mese non e' mai stato osservato.
  double fattorePrevisione(int mese, {int finestraMesi = 3}) {
    final m = perMese(mese);
    if (m.osservazioni == 0 || mediaMensileCent <= 0) return 1;
    final finestra = [
      for (var k = 1; k <= finestraMesi; k++)
        if (perMese((mese - 1 - k) % 12 + 1) case final x when x.osservazioni > 0) x,
    ];
    if (finestra.isEmpty) return 1;
    final base = finestra.fold(0.0, (t, x) => t + x.indice) / finestra.length;
    if (base <= 0) return 1;
    return (m.indice / base).clamp(0.5, 2.0);
  }
}

/// Dalle uscite di ogni mese ("YYYY-MM" -> centesimi, positivi) e, per gli
/// stessi mesi, dalla spesa per categoria. Contano solo i mesi con spese;
/// con meno di [minimoMesi] mesi non si dice nulla (null).
Stagionalita? calcolaStagionalita({
  required Map<String, int> uscitePerMese,
  Map<String, Map<String, int>> categoriePerMese = const {},
  int minimoMesi = 12,
}) {
  final validi = <String, int>{};
  for (final e in uscitePerMese.entries) {
    if (e.value > 0 && _meseDi(e.key) != null) validi[e.key] = e.value;
  }
  if (validi.length < minimoMesi) return null;
  final n = validi.length;
  final media = (validi.values.fold<int>(0, (t, v) => t + v) / n).round();

  // media di ogni categoria su tutti i mesi validi (i mesi senza quella spesa valgono 0)
  final totaliCategorie = <String, int>{};
  for (final k in validi.keys) {
    for (final e in (categoriePerMese[k] ?? const {}).entries) {
      totaliCategorie.update(e.key, (v) => v + e.value, ifAbsent: () => e.value);
    }
  }

  final mesi = <MeseTipo>[];
  for (var mese = 1; mese <= 12; mese++) {
    final chiavi = [
      for (final k in validi.keys)
        if (_meseDi(k) == mese) k
    ];
    if (chiavi.isEmpty) {
      mesi.add(MeseTipo(mese: mese, mediaCent: media, osservazioni: 0, mediaAnnuaCent: media));
      continue;
    }
    final mediaMese = (chiavi.fold<int>(0, (t, k) => t + validi[k]!) / chiavi.length).round();
    final categorie = <CategoriaStagionale>[];
    for (final e in totaliCategorie.entries) {
      final nelMese = chiavi.fold<int>(0, (t, k) => t + (categoriePerMese[k]?[e.key] ?? 0)) / chiavi.length;
      final extra = (nelMese - e.value / n).round();
      if (extra >= 1000) categorie.add(CategoriaStagionale(e.key, extra));
    }
    categorie.sort((a, b) => b.extraCent.compareTo(a.extraCent));
    mesi.add(
      MeseTipo(
        mese: mese,
        mediaCent: mediaMese,
        osservazioni: chiavi.length,
        mediaAnnuaCent: media,
        categorie: categorie.take(3).toList(),
      ),
    );
  }
  return Stagionalita(mesi: mesi, mediaMensileCent: media, mesiOsservati: n);
}

int? _meseDi(String chiave) {
  if (chiave.length < 7) return null;
  final m = int.tryParse(chiave.substring(5, 7));
  return m == null || m < 1 || m > 12 ? null : m;
}
