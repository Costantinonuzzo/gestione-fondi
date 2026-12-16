/// Importi in centesimi interi: nessun double nei calcoli contabili.
library;

/// Converte un importo testuale in centesimi senza passare da double.
///
/// Accetta formati come `-85.40`, `85,4`, `1,234.56`, `1.234,56`, `€ 12`,
/// `+3.00`. Lancia [FormatException] se il testo non e' un importo valido
/// o ha piu' di due decimali.
int centesimiDaTesto(String testo) {
  var s = testo.trim().replaceAll(RegExp(r'[\s €$£]'), '');
  if (s.isEmpty) throw FormatException('Importo vuoto', testo);

  var negativo = false;
  if (s.startsWith('-') || s.startsWith('−')) {
    negativo = true;
    s = s.substring(1);
  } else if (s.startsWith('+')) {
    s = s.substring(1);
  } else if (s.startsWith('(') && s.endsWith(')')) {
    negativo = true;
    s = s.substring(1, s.length - 1);
  }

  // Il separatore decimale e' l'ultimo tra '.' e ',' se seguito da 1-2 cifre finali.
  final ultimo = s.lastIndexOf(RegExp(r'[.,]'));
  String interi;
  String decimali;
  if (ultimo >= 0 && RegExp(r'^\d{1,2}$').hasMatch(s.substring(ultimo + 1))) {
    interi = s.substring(0, ultimo);
    decimali = s.substring(ultimo + 1);
  } else if (ultimo >= 0 && RegExp(r'^\d{3}$').hasMatch(s.substring(ultimo + 1))) {
    // separatore delle migliaia (es. "1.234" o "1,234")
    interi = s;
    decimali = '';
  } else if (ultimo >= 0) {
    throw FormatException('Importo con troppi decimali', testo);
  } else {
    interi = s;
    decimali = '';
  }
  interi = interi.replaceAll(RegExp(r'[.,’\x27]'), '');
  if (!RegExp(r'^\d+$').hasMatch(interi)) {
    throw FormatException('Importo non valido', testo);
  }
  final cent = int.parse(interi) * 100 + int.parse(decimali.padRight(2, '0'));
  return negativo ? -cent : cent;
}

/// Come [centesimiDaTesto], ma per un importo scritto a mano in italiano:
/// la virgola e' sempre il separatore dei decimali. "12,345" non e' 12.345 €
/// (come in un estratto conto inglese) ma un errore: troppi decimali.
/// "1.234" resta 1.234 € e "1.234,56" resta 1.234,56 €.
int centesimiDigitati(String testo) {
  final s = testo.trim();
  final virgola = s.lastIndexOf(',');
  if (virgola >= 0 && RegExp(r'^\d{3,}$').hasMatch(s.substring(virgola + 1).replaceAll(RegExp(r'[\s €]'), ''))) {
    throw FormatException('Importo con troppi decimali', testo);
  }
  return centesimiDaTesto(testo);
}

/// Formatta centesimi in stile italiano: `-1.234,56 €`.
String formattaEuro(int centesimi, {String simbolo = '€'}) {
  final negativo = centesimi < 0;
  final assoluto = centesimi.abs();
  final interi = (assoluto ~/ 100).toString();
  final dec = (assoluto % 100).toString().padLeft(2, '0');
  final buffer = StringBuffer();
  for (var i = 0; i < interi.length; i++) {
    if (i > 0 && (interi.length - i) % 3 == 0) buffer.write('.');
    buffer.write(interi[i]);
  }
  return '${negativo ? '-' : ''}$buffer,$dec $simbolo';
}
