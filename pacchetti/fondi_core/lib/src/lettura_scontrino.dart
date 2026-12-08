/// Lettura di uno scontrino dal testo riconosciuto sul telefono (OCR fatto
/// dal dispositivo, nessun servizio esterno): totale, data e negozio.
library;

/// Quello che si e' capito dello scontrino; ogni campo puo' mancare.
class LetturaScontrino {
  const LetturaScontrino({this.totaleCent, this.data, this.negozio});

  /// Positivo.
  final int? totaleCent;
  final DateTime? data;
  final String? negozio;

  bool get vuota => totaleCent == null && data == null && negozio == null;

  @override
  String toString() => 'LetturaScontrino($totaleCent, $data, $negozio)';
}

// Parole che indicano il totale, dalla piu' affidabile.
const _chiaviTotale = [
  'TOTALE COMPLESSIVO',
  'TOTALE DOCUMENTO',
  'TOTALE EURO',
  'TOTALE EUR',
  'TOTALE €',
  'IMPORTO PAGATO',
  'PAGAMENTO ELETTRONICO',
  'PAGAMENTO CARTA',
  'TOTALE DA PAGARE',
  'TOTALE',
  'IMPORTO',
  'TOT.',
  'TOT ',
];

// Righe che hanno importi ma non il totale.
const _nonTotale = [
  'SUBTOTALE',
  'SUB TOTALE',
  'IVA',
  'IMPONIBILE',
  'SCONTO',
  'SCONTI',
  'RESTO',
  'CONTANTE',
  'CONTANTI',
  'NON RISCOSSO',
  'RISPARMIO',
  'PUNTI',
  'BUONO',
];

const _nonNegozio = [
  'DOCUMENTO',
  'COMMERCIALE',
  'SCONTRINO',
  'FISCALE',
  'VENDITA',
  'PRESTAZIONE',
  'P.IVA',
  'P. IVA',
  'PARTITA',
  'C.F.',
  'COD. FISC',
  'TEL',
  'VIA ',
  'VIALE',
  'PIAZZA',
  'CORSO ',
  'WWW',
  'HTTP',
  '@',
  'BENVENUT',
  'GRAZIE',
];

const _mesi = {
  'GEN': 1,
  'FEB': 2,
  'MAR': 3,
  'APR': 4,
  'MAG': 5,
  'GIU': 6,
  'LUG': 7,
  'AGO': 8,
  'SET': 9,
  'OTT': 10,
  'NOV': 11,
  'DIC': 12,
};

final _data = RegExp(r'(?<!\d)(\d{1,2})\s?[/\-.]\s?(\d{1,2})\s?[/\-.]\s?(\d{4}|\d{2})(?!\d)');
final _dataMese = RegExp(
    r'(?<!\d)(\d{1,2})\s+(GEN|FEB|MAR|APR|MAG|GIU|LUG|AGO|SET|OTT|NOV|DIC)[A-Z]*\.?\s+(\d{4}|\d{2})(?!\d)');
final _importo = RegExp(r'(?<![\d.,])(\d{1,3}(?:[.\s]\d{3})+|\d+)\s?[,.]\s?(\d{2})(?![\d])');

/// Importi con due decimali in una riga, da sinistra a destra (le date tolte prima).
List<int> importiInRiga(String riga) {
  final senzaDate = riga.replaceAll(_data, ' ').replaceAll(RegExp(r'\d{1,2}:\d{2}(:\d{2})?'), ' ');
  return [
    for (final m in _importo.allMatches(senzaDate))
      int.parse(m.group(1)!.replaceAll(RegExp(r'[.\s]'), '')) * 100 + int.parse(m.group(2)!),
  ];
}

DateTime? _dataValida(int g, int m, int a, DateTime oggi) {
  if (a < 100) a += 2000;
  if (m < 1 || m > 12 || g < 1 || g > 31) return null;
  final d = DateTime(a, m, g);
  if (d.month != m) return null; // 31/02
  final limite = DateTime(oggi.year, oggi.month, oggi.day + 1);
  if (d.isAfter(limite) || d.isBefore(DateTime(oggi.year - 3))) return null;
  return d;
}

DateTime? _trovaData(List<String> righe, DateTime oggi) {
  DateTime? prima;
  for (final r in righe) {
    final conData = r.contains('DATA');
    for (final m in _data.allMatches(r)) {
      final d = _dataValida(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!), oggi);
      if (d == null) continue;
      if (conData) return d;
      prima ??= d;
    }
    for (final m in _dataMese.allMatches(r)) {
      final d = _dataValida(int.parse(m.group(1)!), _mesi[m.group(2)!]!, int.parse(m.group(3)!), oggi);
      if (d == null) continue;
      if (conData) return d;
      prima ??= d;
    }
  }
  return prima;
}

int? _trovaTotale(List<String> righe) {
  bool escluso(String r) => _nonTotale.any((p) => r.contains(p) && !r.contains('TOTALE COMPLESSIVO'));
  for (final chiave in _chiaviTotale) {
    for (var i = 0; i < righe.length; i++) {
      final r = righe[i];
      if (!r.contains(chiave)) continue;
      if (escluso(r) && !_chiaviTotale.take(9).any(r.contains)) continue;
      final qui = importiInRiga(r.substring(r.indexOf(chiave) + chiave.length));
      if (qui.isNotEmpty) return qui.last;
      // l'importo a volte finisce nella riga dopo
      if (i + 1 < righe.length && !escluso(righe[i + 1])) {
        final dopo = importiInRiga(righe[i + 1]);
        if (dopo.length == 1) return dopo.single;
      }
    }
  }
  // senza parole chiave: l'importo che compare piu' volte (totale e pagamento), poi il piu' grande
  final conteggio = <int, int>{};
  for (final r in righe) {
    if (escluso(r)) continue;
    for (final v in importiInRiga(r)) {
      if (v > 0 && v < 1000000) conteggio.update(v, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  if (conteggio.isEmpty) return null;
  final ripetuti = [
    for (final e in conteggio.entries)
      if (e.value > 1) e.key,
  ];
  if (ripetuti.isNotEmpty) return ripetuti.reduce((a, b) => a > b ? a : b);
  return conteggio.keys.reduce((a, b) => a > b ? a : b);
}

String _maiuscole(String s) => s
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .where((p) => p.isNotEmpty)
    .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
    .join(' ');

String? _trovaNegozio(List<String> originali) {
  for (final riga in originali.take(6)) {
    final r = riga.trim();
    final su = r.toUpperCase();
    final lettere = RegExp(r'[A-Za-zÀ-ÿ]').allMatches(r).length;
    if (lettere < 3 || lettere < r.length / 2) continue;
    if (_nonNegozio.any(su.contains)) continue;
    if (_data.hasMatch(r)) continue;
    final pulito = r
        .replaceAll(
            RegExp(r'\b(S\.?R\.?L\.?S?|S\.?P\.?A\.?|S\.?N\.?C\.?|S\.?A\.?S\.?)\.?$', caseSensitive: false),
            '')
        .replaceAll(RegExp(r'[*#=_]+'), ' ')
        .trim();
    if (pulito.length < 3) continue;
    return _maiuscole(pulito);
  }
  return null;
}

/// Legge totale, data e negozio dal testo riconosciuto (una riga per riga dello scontrino).
LetturaScontrino leggiTestoScontrino(String testo, {required DateTime oggi}) {
  final originali = [
    for (final r in testo.split(RegExp(r'\r?\n')))
      if (r.trim().isNotEmpty) r.trim(),
  ];
  final righe = [for (final r in originali) r.toUpperCase().replaceAll(RegExp(r'\s+'), ' ')];
  final totale = _trovaTotale(righe);
  final data = _trovaData(righe, oggi);
  // senza totale ne' data probabilmente non e' uno scontrino
  if (totale == null && data == null) return const LetturaScontrino();
  return LetturaScontrino(totaleCent: totale, data: data, negozio: _trovaNegozio(originali));
}

/// Un pezzo di testo riconosciuto con la sua posizione nella foto.
class PezzoTesto {
  const PezzoTesto(this.testo, {required this.sinistra, required this.alto, required this.basso});
  final String testo;
  final double sinistra;
  final double alto;
  final double basso;

  double get centro => (alto + basso) / 2;
  double get altezza => basso - alto;
}

/// Rimette insieme le righe dello scontrino: il riconoscimento divide spesso
/// la descrizione e l'importo in blocchi diversi. I pezzi con il centro alla
/// stessa altezza (entro meta' riga) diventano una riga, da sinistra a destra.
String ricomponiRighe(List<PezzoTesto> pezzi) {
  final ordinati = [...pezzi]..sort((a, b) => a.centro.compareTo(b.centro));
  final righe = <List<PezzoTesto>>[];
  for (final p in ordinati) {
    final ultima = righe.isEmpty ? null : righe.last;
    if (ultima != null) {
      final rif = ultima.first;
      final tolleranza = (rif.altezza < p.altezza ? rif.altezza : p.altezza) / 2;
      if ((p.centro - rif.centro).abs() <= tolleranza) {
        ultima.add(p);
        continue;
      }
    }
    righe.add([p]);
  }
  return [
    for (final r in righe)
      (r..sort((a, b) => a.sinistra.compareTo(b.sinistra))).map((p) => p.testo).join(' '),
  ].join('\n');
}
