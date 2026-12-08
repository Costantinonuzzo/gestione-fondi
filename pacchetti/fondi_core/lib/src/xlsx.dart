import 'dart:convert';
import 'dart:typed_data';

/// Formati di cella disponibili nei file Excel generati.
enum Stile {
  normale(0),
  grassetto(1),
  intestazione(2),
  titolo(3),
  euro(4),
  euroGrassetto(5),
  data(6),
  percentuale(7),
  percentualeGrassetto(8),
  sottotitolo(9),
  intestazioneNumero(10);

  const Stile(this.indice);
  final int indice;
}

/// Una cella: testo, numero o data, con il suo stile.
class Cella {
  const Cella.testo(String this.testo, {this.stile = Stile.normale})
      : numero = null,
        data = null;
  const Cella.numero(num this.numero, {this.stile = Stile.normale})
      : testo = null,
        data = null;
  Cella.euro(int cent, {bool grassetto = false})
      : numero = cent / 100,
        testo = null,
        data = null,
        stile = grassetto ? Stile.euroGrassetto : Stile.euro;
  const Cella.data(DateTime this.data)
      : testo = null,
        numero = null,
        stile = Stile.data;
  const Cella.percentuale(double this.numero, {bool grassetto = false})
      : testo = null,
        data = null,
        stile = grassetto ? Stile.percentualeGrassetto : Stile.percentuale;

  final String? testo;
  final num? numero;
  final DateTime? data;
  final Stile stile;
}

/// Un foglio di lavoro.
class Foglio {
  Foglio(this.nome, {this.larghezze = const [], this.righeBloccate = 0, this.colonneBloccate = 0});

  final String nome;

  /// Larghezza delle colonne, in caratteri.
  final List<double> larghezze;

  /// Righe e colonne che restano ferme scorrendo (intestazioni).
  final int righeBloccate;
  final int colonneBloccate;
  final righe = <List<Cella?>>[];

  /// Filtro automatico: (prima riga, ultima riga, numero di colonne), righe da 0.
  (int, int, int)? filtro;

  void riga(List<Cella?> celle) => righe.add(celle);
  void vuota() => righe.add(const []);
}

/// Nome di colonna in stile Excel: 0 -> A, 26 -> AA.
String colonna(int i) {
  var n = i + 1;
  var nome = '';
  while (n > 0) {
    nome = String.fromCharCode(65 + (n - 1) % 26) + nome;
    n = (n - 1) ~/ 26;
  }
  return nome;
}

String _xml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    // caratteri di controllo non ammessi in XML
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

/// Numero di serie Excel di una data (giorni dal 30/12/1899).
int seriale(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1899, 12, 30)).inDays;

/// Nome valido per un foglio: al massimo 31 caratteri, senza []:*?/\
String nomeFoglio(String nome) {
  final pulito = nome.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  return pulito.length <= 31 ? pulito : pulito.substring(0, 31);
}

String _foglioXml(Foglio f) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ')
    ..write('xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">');
  // in stampa le colonne stanno in una pagina di larghezza
  b.write('<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>');
  b.write('<sheetViews><sheetView workbookViewId="0">');
  if (f.righeBloccate > 0 || f.colonneBloccate > 0) {
    final cella = '${colonna(f.colonneBloccate)}${f.righeBloccate + 1}';
    final pannello = f.righeBloccate > 0 && f.colonneBloccate > 0
        ? 'bottomRight'
        : f.righeBloccate > 0
            ? 'bottomLeft'
            : 'topRight';
    b.write('<pane');
    if (f.colonneBloccate > 0) b.write(' xSplit="${f.colonneBloccate}"');
    if (f.righeBloccate > 0) b.write(' ySplit="${f.righeBloccate}"');
    b.write(' topLeftCell="$cella" activePane="$pannello" state="frozen"/>');
    b.write('<selection pane="$pannello" activeCell="$cella" sqref="$cella"/>');
  }
  b.write('</sheetView></sheetViews>');
  b.write('<sheetFormatPr defaultRowHeight="15"/>');
  if (f.larghezze.isNotEmpty) {
    b.write('<cols>');
    for (var i = 0; i < f.larghezze.length; i++) {
      b.write('<col min="${i + 1}" max="${i + 1}" width="${f.larghezze[i]}" customWidth="1"/>');
    }
    b.write('</cols>');
  }
  b.write('<sheetData>');
  for (var r = 0; r < f.righe.length; r++) {
    final celle = f.righe[r];
    if (celle.isEmpty) continue;
    b.write('<row r="${r + 1}">');
    for (var c = 0; c < celle.length; c++) {
      final x = celle[c];
      if (x == null) continue;
      final rif = '${colonna(c)}${r + 1}';
      final s = x.stile.indice == 0 ? '' : ' s="${x.stile.indice}"';
      if (x.testo != null) {
        b.write('<c r="$rif"$s t="inlineStr"><is><t xml:space="preserve">${_xml(x.testo!)}</t></is></c>');
      } else if (x.numero != null) {
        final n = x.numero!;
        final v = n is int || n == n.roundToDouble() && n.abs() < 1e15 ? n.round().toString() : n.toString();
        b.write('<c r="$rif"$s><v>${n.isFinite ? v : 0}</v></c>');
      } else if (x.data != null) {
        b.write('<c r="$rif"$s><v>${seriale(x.data!)}</v></c>');
      }
    }
    b.write('</row>');
  }
  b.write('</sheetData>');
  if (f.filtro case (final da, final a, final colonne)) {
    b.write('<autoFilter ref="A${da + 1}:${colonna(colonne - 1)}${a + 1}"/>');
  }
  b.write('<pageMargins left="0.5" right="0.5" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>');
  b.write('<pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="0"/>');
  b.write('</worksheet>');
  return b.toString();
}

const _stili = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="3">
<numFmt numFmtId="164" formatCode="#,##0.00\\ &quot;€&quot;;[Red]\\-#,##0.00\\ &quot;€&quot;"/>
<numFmt numFmtId="165" formatCode="dd/mm/yyyy"/>
<numFmt numFmtId="166" formatCode="0.0%"/>
</numFmts>
<fonts count="4">
<font><sz val="11"/><name val="Calibri"/><family val="2"/></font>
<font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font>
<font><b/><sz val="14"/><name val="Calibri"/><family val="2"/></font>
<font><sz val="10"/><color rgb="FF5F6368"/><name val="Calibri"/><family val="2"/></font>
</fonts>
<fills count="3">
<fill><patternFill patternType="none"/></fill>
<fill><patternFill patternType="gray125"/></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFE8EEF7"/><bgColor indexed="64"/></patternFill></fill>
</fills>
<borders count="2">
<border><left/><right/><top/><bottom/><diagonal/></border>
<border><left/><right/><top/><bottom style="thin"><color rgb="FF9AA0A6"/></bottom><diagonal/></border>
</borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="11">
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment wrapText="1" vertical="center"/></xf>
<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
<xf numFmtId="164" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>
<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
<xf numFmtId="166" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>
<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="right" wrapText="1" vertical="center"/></xf>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normale" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>''';

/// Crea un file .xlsx. [comprimi] (deflate grezzo, es. ZLibEncoder(raw: true)
/// di dart:io) riduce la dimensione; senza, i file sono salvati non compressi.
Uint8List creaXlsx(
  List<Foglio> fogli, {
  String autore = 'Gestione Fondi',
  DateTime? creato,
  List<int> Function(List<int>)? comprimi,
}) {
  final quando = (creato ?? DateTime.now()).toUtc();
  final nomi = <String>[];
  for (final f in fogli) {
    var n = nomeFoglio(f.nome);
    var i = 2;
    while (nomi.contains(n)) {
      n = nomeFoglio('${f.nome} ${i++}');
    }
    nomi.add(n);
  }
  final file = <String, String>{
    '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '${[
      for (var i = 1; i <= fogli.length; i++)
        '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
    ].join()}'
        '<Override PartName="/xl/styles.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '<Override PartName="/docProps/core.xml" '
        'ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
        '</Types>',
    '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
        'Target="xl/workbook.xml"/>'
        '<Relationship Id="rId2" '
        'Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" '
        'Target="docProps/core.xml"/>'
        '</Relationships>',
    'docProps/core.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
        '<dc:creator>${_xml(autore)}</dc:creator>'
        '<dcterms:created xsi:type="dcterms:W3CDTF">${quando.toIso8601String().split('.').first}Z</dcterms:created>'
        '</cp:coreProperties>',
    'xl/workbook.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<bookViews><workbookView activeTab="0"/></bookViews><sheets>'
        '${[
      for (var i = 0; i < fogli.length; i++)
        '<sheet name="${_xml(nomi[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'
    ].join()}'
        '</sheets>${_nomiFiltri(fogli, nomi)}</workbook>',
    'xl/_rels/workbook.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '${[
      for (var i = 1; i <= fogli.length; i++)
        '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'
    ].join()}'
        '<Relationship Id="rId${fogli.length + 1}" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/styles.xml': _stili,
    for (var i = 0; i < fogli.length; i++) 'xl/worksheets/sheet${i + 1}.xml': _foglioXml(fogli[i]),
  };
  return creaZip({for (final e in file.entries) e.key: utf8.encode(e.value)}, comprimi: comprimi);
}

String _nomiFiltri(List<Foglio> fogli, List<String> nomi) {
  final b = StringBuffer();
  for (var i = 0; i < fogli.length; i++) {
    if (fogli[i].filtro case (final da, final a, final colonne)) {
      final nome = nomi[i].replaceAll("'", "''");
      b.write(
        '<definedName name="_xlnm._FilterDatabase" localSheetId="$i" hidden="1">'
        "'${_xml(nome)}'!\$A\$${da + 1}:\$${colonna(colonne - 1)}\$${a + 1}</definedName>",
      );
    }
  }
  return b.isEmpty ? '' : '<definedNames>$b</definedNames>';
}

final _tabellaCrc = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int crc32(List<int> dati) {
  var c = 0xFFFFFFFF;
  for (final b in dati) {
    c = _tabellaCrc[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

/// Archivio zip minimo (senza cartelle ne' commenti).
Uint8List creaZip(Map<String, List<int>> file, {List<int> Function(List<int>)? comprimi}) {
  final out = BytesBuilder();
  final centrale = BytesBuilder();
  // data fissa 01/01/2026 00:00 in formato DOS
  const ora = 0;
  const data = ((2026 - 1980) << 9) | (1 << 5) | 1;
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  var n = 0;
  for (final e in file.entries) {
    final nome = utf8.encode(e.key);
    final crc = crc32(e.value);
    final compressi = comprimi?.call(e.value);
    final usa = compressi != null && compressi.length < e.value.length;
    final contenuto = usa ? compressi : e.value;
    final metodo = usa ? 8 : 0;
    final offset = out.length;
    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0x0800);
    u16(out, metodo);
    u16(out, ora);
    u16(out, data);
    u32(out, crc);
    u32(out, contenuto.length);
    u32(out, e.value.length);
    u16(out, nome.length);
    u16(out, 0);
    out.add(nome);
    out.add(contenuto);

    u32(centrale, 0x02014b50);
    u16(centrale, 20);
    u16(centrale, 20);
    u16(centrale, 0x0800);
    u16(centrale, metodo);
    u16(centrale, ora);
    u16(centrale, data);
    u32(centrale, crc);
    u32(centrale, contenuto.length);
    u32(centrale, e.value.length);
    u16(centrale, nome.length);
    u16(centrale, 0);
    u16(centrale, 0);
    u16(centrale, 0);
    u16(centrale, 0);
    u32(centrale, 0);
    u32(centrale, offset);
    centrale.add(nome);
    n++;
  }
  final inizioCentrale = out.length;
  final dimCentrale = centrale.length;
  out.add(centrale.takeBytes());
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, n);
  u16(out, n);
  u32(out, dimCentrale);
  u32(out, inizioCentrale);
  u16(out, 0);
  return out.takeBytes();
}
