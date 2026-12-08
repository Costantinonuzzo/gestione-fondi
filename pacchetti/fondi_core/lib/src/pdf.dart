/// Un piccolo scrittore di PDF senza librerie: pagine A4, testo con i
/// caratteri standard Helvetica (codifica WinAnsi: lettere accentate e €),
/// rettangoli e linee. Basta per i resoconti; le coordinate partono
/// dall'angolo in alto a sinistra, in punti (1/72 di pollice).
library;

import 'dart:convert';
import 'dart:typed_data';

/// Colore RGB (0xRRGGBB).
class ColorePdf {
  const ColorePdf(this.rgb);
  final int rgb;

  static const nero = ColorePdf(0x1F2328);
  static const grigio = ColorePdf(0x5F6670);
  static const grigioChiaro = ColorePdf(0xE4E7EB);
  static const sfondo = ColorePdf(0xF4F5F7);
  static const bianco = ColorePdf(0xFFFFFF);

  String _componenti() {
    String c(int v) => _numero(v / 255);
    return '${c((rgb >> 16) & 0xFF)} ${c((rgb >> 8) & 0xFF)} ${c(rgb & 0xFF)}';
  }
}

enum AllineamentoPdf { sinistra, destra, centro }

String _numero(double v) {
  final s = v.toStringAsFixed(2);
  if (!s.contains('.')) return s;
  final t = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return t == '-0' ? '0' : t;
}

// Larghezze (millesimi di em) dei caratteri ASCII 32..126 di Helvetica.
const _normale = [
  278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, //
  556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556, //
  1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778, //
  667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556, //
  333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556, //
  556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584,
];

// Le stesse per Helvetica-Bold.
const _grassetto = [
  278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278, //
  556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 333, 333, 584, 584, 584, 611, //
  975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778, //
  667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333, 278, 333, 584, 556, //
  333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611, //
  611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584,
];

// Caratteri fuori dall'ASCII che esistono in WinAnsi, con il loro codice.
const _winAnsi = {
  0x20AC: 0x80, // €
  0x2026: 0x85, // …
  0x2018: 0x91,
  0x2019: 0x92,
  0x201C: 0x93,
  0x201D: 0x94,
  0x2022: 0x95, // •
  0x2013: 0x96, // –
  0x2014: 0x97, // —
};

const _lettereBase = {
  'àáâãäå': 'a',
  'èéêë': 'e',
  'ìíîï': 'i',
  'òóôõöø': 'o',
  'ùúûü': 'u',
  'ç': 'c',
  'ñ': 'n',
  'ÀÁÂÃÄÅ': 'A',
  'ÈÉÊË': 'E',
  'ÌÍÎÏ': 'I',
  'ÒÓÔÕÖØ': 'O',
  'ÙÚÛÜ': 'U',
  'Ç': 'C',
  'Ñ': 'N',
};

final _base = {
  for (final e in _lettereBase.entries)
    for (final c in e.key.runes) c: e.value.codeUnitAt(0),
};

/// Codice WinAnsi di un carattere, o '?' se non esiste.
int _codice(int rune) {
  if (rune >= 32 && rune <= 126) return rune;
  if (rune >= 0xA0 && rune <= 0xFF) return rune; // Latin-1 = WinAnsi qui
  if (rune == 0x202F || rune == 0x2009) return 0x20; // spazi sottili
  return _winAnsi[rune] ?? 0x3F;
}

int _larghezzaCarattere(int rune, bool grassetto) {
  final tabella = grassetto ? _grassetto : _normale;
  if (rune >= 32 && rune <= 126) return tabella[rune - 32];
  final base = _base[rune];
  if (base != null) return tabella[base - 32];
  return switch (rune) {
    0x20AC || 0x2013 => 556,
    0x2026 || 0x2014 => 1000,
    0x2018 || 0x2019 => grassetto ? 278 : 222,
    0x201C || 0x201D => grassetto ? 500 : 333,
    0x2022 => 350,
    0xB7 || 0xA0 || 0x202F || 0x2009 => 278,
    0xB0 => 400,
    _ => 556,
  };
}

/// Larghezza in punti di [testo] scritto a [corpo] punti.
double larghezzaTesto(String testo, double corpo, {bool grassetto = false}) {
  var t = 0;
  for (final r in testo.runes) {
    t += _larghezzaCarattere(r, grassetto);
  }
  return t * corpo / 1000;
}

/// Accorcia [testo] con "…" finche' non sta in [massimo] punti.
String accorciaTesto(String testo, double massimo, double corpo, {bool grassetto = false}) {
  if (larghezzaTesto(testo, corpo, grassetto: grassetto) <= massimo) return testo;
  final r = testo.runes.toList();
  for (var n = r.length - 1; n > 0; n--) {
    final s = '${String.fromCharCodes(r.take(n)).trimRight()}…';
    if (larghezzaTesto(s, corpo, grassetto: grassetto) <= massimo) return s;
  }
  return '…';
}

String _stringa(String s) {
  final b = StringBuffer('(');
  for (final r in s.runes) {
    final c = _codice(r);
    if (c == 0x28 || c == 0x29 || c == 0x5C) {
      b.write('\\${String.fromCharCode(c)}');
    } else if (c < 32 || c > 126) {
      b.write('\\${c.toRadixString(8).padLeft(3, '0')}');
    } else {
      b.writeCharCode(c);
    }
  }
  b.write(')');
  return b.toString();
}

class PaginaPdf {
  PaginaPdf._();

  static const larghezza = 595.28;
  static const altezza = 841.89;

  final _c = StringBuffer();

  double _y(double y) => altezza - y;

  /// Rettangolo pieno con l'angolo in alto a sinistra in ([x], [y]).
  void rettangolo(double x, double y, double l, double h, ColorePdf colore) {
    if (l <= 0 || h <= 0) return;
    _c.writeln(
      '${colore._componenti()} rg ${_numero(x)} ${_numero(_y(y + h))} ${_numero(l)} ${_numero(h)} re f',
    );
  }

  void linea(double x1, double y1, double x2, double y2, ColorePdf colore, {double spessore = 0.5}) {
    _c.writeln(
      '${colore._componenti()} RG ${_numero(spessore)} w ${_numero(x1)} ${_numero(_y(y1))} m '
      '${_numero(x2)} ${_numero(_y(y2))} l S',
    );
  }

  /// Testo con la linea di base a [y]; con [allinea] destra, [x] e' il bordo destro.
  void testo(
    double x,
    double y,
    String s, {
    double corpo = 10,
    bool grassetto = false,
    ColorePdf colore = ColorePdf.nero,
    AllineamentoPdf allinea = AllineamentoPdf.sinistra,
  }) {
    if (s.isEmpty) return;
    final l = larghezzaTesto(s, corpo, grassetto: grassetto);
    final inizio = switch (allinea) {
      AllineamentoPdf.sinistra => x,
      AllineamentoPdf.destra => x - l,
      AllineamentoPdf.centro => x - l / 2,
    };
    _c.writeln(
      'BT /${grassetto ? 'F2' : 'F1'} ${_numero(corpo)} Tf ${colore._componenti()} rg '
      '${_numero(inizio)} ${_numero(_y(y))} Td ${_stringa(s)} Tj ET',
    );
  }
}

/// Documento con piu' pagine A4 verticali.
class DocumentoPdf {
  final pagine = <PaginaPdf>[];

  PaginaPdf nuovaPagina() {
    final p = PaginaPdf._();
    pagine.add(p);
    return p;
  }

  /// I byte del file. [comprimi] (zlib) riduce il peso dei contenuti.
  Uint8List salva({String titolo = '', DateTime? creato, List<int> Function(List<int>)? comprimi}) {
    if (pagine.isEmpty) nuovaPagina();
    final out = BytesBuilder(copy: false);
    final posizioni = <int>[];
    void scrivi(String s) => out.add(latin1.encode(s));
    void oggetto(int n, List<int> corpo) {
      posizioni.add(out.length);
      assert(posizioni.length == n);
      scrivi('$n 0 obj\n');
      out.add(corpo);
      scrivi('\nendobj\n');
    }

    scrivi('%PDF-1.4\n');
    out.add([0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);
    final kids = [for (var i = 0; i < pagine.length; i++) '${6 + 2 * i} 0 R'].join(' ');
    oggetto(1, latin1.encode('<< /Type /Catalog /Pages 2 0 R >>'));
    oggetto(2, latin1.encode('<< /Type /Pages /Kids [$kids] /Count ${pagine.length} >>'));
    oggetto(
      3,
      latin1.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>'),
    );
    oggetto(
      4,
      latin1.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'),
    );
    final d = creato ?? DateTime.now();
    String due(int v) => v.toString().padLeft(2, '0');
    final quando = 'D:${d.year}${due(d.month)}${due(d.day)}${due(d.hour)}${due(d.minute)}${due(d.second)}';
    oggetto(
      5,
      latin1.encode(
        '<< /Title ${_stringa(titolo)} /Producer (Gestione Fondi) /Creator (Gestione Fondi) '
        '/CreationDate ($quando) >>',
      ),
    );
    for (var i = 0; i < pagine.length; i++) {
      final n = 6 + 2 * i;
      oggetto(
        n,
        latin1.encode(
          '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${_numero(PaginaPdf.larghezza)} '
          '${_numero(PaginaPdf.altezza)}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> '
          '/Contents ${n + 1} 0 R >>',
        ),
      );
      final grezzo = latin1.encode(pagine[i]._c.toString());
      final dati = comprimi == null ? grezzo : comprimi(grezzo);
      oggetto(n + 1, [
        ...latin1.encode(
          '<< /Length ${dati.length}${comprimi == null ? '' : ' /Filter /FlateDecode'} >>\nstream\n',
        ),
        ...dati,
        ...latin1.encode('\nendstream'),
      ]);
    }
    final xref = out.length;
    final totale = posizioni.length + 1;
    scrivi('xref\n0 $totale\n0000000000 65535 f \n');
    for (final p in posizioni) {
      scrivi('${p.toString().padLeft(10, '0')} 00000 n \n');
    }
    scrivi('trailer\n<< /Size $totale /Root 1 0 R /Info 5 0 R >>\nstartxref\n$xref\n%%EOF\n');
    return out.takeBytes();
  }
}
