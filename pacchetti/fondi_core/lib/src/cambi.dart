/// Cambi di riferimento della Banca centrale europea: quante unita' di una
/// valuta vale 1 euro, giorno per giorno (giorni lavorativi, pubblicati verso
/// le 16). Gratuiti, senza chiave: un file XML per oggi e uno per gli
/// ultimi 90 giorni.
library;

const urlCambiBceOggi = 'https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml';
const urlCambiBce90Giorni = 'https://www.ecb.europa.eu/stats/eurofxref/eurofxref-hist-90d.xml';

DateTime _g(DateTime d) => DateTime(d.year, d.month, d.day);

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Tassi per giorno: `tassi[giorno]['USD']` = dollari per 1 euro.
class TabellaCambi {
  TabellaCambi(Map<DateTime, Map<String, double>> tassi, {this.scaricata})
      : _tassi = Map.unmodifiable({
          for (final e in tassi.entries)
            if (e.value.isNotEmpty) _g(e.key): Map<String, double>.unmodifiable(e.value),
        });

  TabellaCambi.vuota() : this(const {});

  final Map<DateTime, Map<String, double>> _tassi;

  /// Quando e' stata scaricata dalla BCE (null se costruita a mano).
  final DateTime? scaricata;

  bool get vuota => _tassi.isEmpty;
  int get giorni => _tassi.length;
  Iterable<DateTime> get date => _tassi.keys;

  /// L'ultimo giorno con quotazioni.
  DateTime? get ultimaData => _tassi.isEmpty ? null : _tassi.keys.reduce((a, b) => a.isAfter(b) ? a : b);

  /// Le valute quotate l'ultimo giorno, in ordine alfabetico.
  List<String> get valute => ultimaData == null ? const [] : (_tassi[ultimaData]!.keys.toList()..sort());

  /// Tasso e giorno della quotazione di [valuta] all'ultimo giorno con dati
  /// non dopo [data] (oggi se null): nel fine settimana vale il venerdi'.
  /// Null se la valuta non c'e' o la data e' prima della prima quotazione.
  (double, DateTime)? quotazione(String valuta, {DateTime? data}) {
    final v = valuta.toUpperCase();
    if (v == 'EUR') return (1, _g(data ?? DateTime.now()));
    final limite = _g(data ?? DateTime.now());
    DateTime? migliore;
    for (final d in _tassi.keys) {
      if (d.isAfter(limite) || !_tassi[d]!.containsKey(v)) continue;
      if (migliore == null || d.isAfter(migliore)) migliore = d;
    }
    return migliore == null ? null : (_tassi[migliore]![v]!, migliore);
  }

  double? tasso(String valuta, {DateTime? data}) => quotazione(valuta, data: data)?.$1;

  /// Centesimi di euro per [centValuta] centesimi di [valuta] al cambio di [data].
  int? inEuro(int centValuta, String valuta, {DateTime? data}) {
    final t = tasso(valuta, data: data);
    return t == null || t <= 0 ? null : (centValuta / t).round();
  }

  /// Centesimi di [valuta] per [centEuro] centesimi di euro al cambio di [data].
  int? inValuta(int centEuro, String valuta, {DateTime? data}) {
    final t = tasso(valuta, data: data);
    return t == null ? null : (centEuro * t).round();
  }

  /// Le due tabelle insieme; per lo stesso giorno vince [altra].
  TabellaCambi unisci(TabellaCambi altra) => TabellaCambi({
        ..._tassi,
        for (final e in altra._tassi.entries) e.key: {...?_tassi[e.key], ...e.value},
      }, scaricata: altra.scaricata ?? scaricata);

  /// Solo gli ultimi [giorni] giorni di quotazioni, per non far crescere la cache.
  TabellaCambi soloUltimi(int giorni) {
    final u = ultimaData;
    if (u == null) return this;
    final dal = DateTime(u.year, u.month, u.day - giorni);
    return TabellaCambi({
      for (final e in _tassi.entries)
        if (!e.key.isBefore(dal)) e.key: e.value,
    }, scaricata: scaricata);
  }

  static final _giorno =
      RegExp(r'''<Cube\s+time=['"](\d{4}-\d{2}-\d{2})['"]\s*>(.*?)</Cube>''', dotAll: true);
  static final _valuta = RegExp(r'''<Cube\s+currency=['"]([A-Za-z]{3})['"]\s+rate=['"]([\d.]+)['"]''');

  /// Dal file XML della BCE (oggi o 90 giorni). FormatException se non ha
  /// nemmeno un giorno di quotazioni.
  static TabellaCambi daXmlBce(String xml, {DateTime? scaricata}) {
    final tassi = <DateTime, Map<String, double>>{};
    for (final g in _giorno.allMatches(xml)) {
      final giorno = DateTime.tryParse(g.group(1)!);
      if (giorno == null) continue;
      final valute = <String, double>{};
      for (final v in _valuta.allMatches(g.group(2)!)) {
        final tasso = double.tryParse(v.group(2)!);
        if (tasso != null && tasso > 0) valute[v.group(1)!.toUpperCase()] = tasso;
      }
      if (valute.isNotEmpty) tassi[giorno] = valute;
    }
    if (tassi.isEmpty) throw const FormatException('Nessuna quotazione nel file della BCE');
    return TabellaCambi(tassi, scaricata: scaricata);
  }

  Map<String, Object?> comeJson() => {
        if (scaricata != null) 'scaricata': scaricata!.toIso8601String(),
        'tassi': {
          for (final e in _tassi.entries) _data(e.key): e.value,
        },
      };

  static TabellaCambi? daJson(Object? j) {
    if (j is! Map) return null;
    final tassi = <DateTime, Map<String, double>>{};
    if (j['tassi'] case final Map giorni) {
      for (final e in giorni.entries) {
        final d = DateTime.tryParse('${e.key}');
        if (d == null || e.value is! Map) continue;
        tassi[d] = {
          for (final v in (e.value as Map).entries)
            if (v.value is num) '${v.key}': (v.value as num).toDouble(),
        };
      }
    }
    return TabellaCambi(tassi, scaricata: DateTime.tryParse('${j['scaricata'] ?? ''}'));
  }
}
