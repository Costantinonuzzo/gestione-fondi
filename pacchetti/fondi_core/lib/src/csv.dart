/// Lettore CSV minimale (RFC 4180): virgolette, separatore configurabile,
/// a capo dentro i campi tra virgolette, BOM iniziale.
library;

List<List<String>> leggiCsv(String testo, {String? separatore}) {
  if (testo.startsWith('﻿')) testo = testo.substring(1);
  final sep = separatore ?? _indovinaSeparatore(testo);
  final righe = <List<String>>[];
  var campi = <String>[];
  final campo = StringBuffer();
  var traVirgolette = false;

  for (var i = 0; i < testo.length; i++) {
    final c = testo[i];
    if (traVirgolette) {
      if (c == '"') {
        if (i + 1 < testo.length && testo[i + 1] == '"') {
          campo.write('"');
          i++;
        } else {
          traVirgolette = false;
        }
      } else {
        campo.write(c);
      }
    } else if (c == '"') {
      traVirgolette = true;
    } else if (c == sep) {
      campi.add(campo.toString());
      campo.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < testo.length && testo[i + 1] == '\n') i++;
      campi.add(campo.toString());
      campo.clear();
      if (!(campi.length == 1 && campi.first.isEmpty)) righe.add(campi);
      campi = <String>[];
    } else {
      campo.write(c);
    }
  }
  if (campo.isNotEmpty || campi.isNotEmpty) {
    campi.add(campo.toString());
    if (!(campi.length == 1 && campi.first.isEmpty)) righe.add(campi);
  }
  return righe;
}

/// Il separatore piu' frequente nelle prime righe (fuori dalle virgolette):
/// alcune banche mettono prima righe di titolo senza separatori.
String _indovinaSeparatore(String testo) {
  final righe = testo
      .split(RegExp(r'\r?\n'))
      .where((r) => r.trim().isNotEmpty)
      .take(30)
      .map((r) => r.replaceAll(RegExp(r'"[^"]*"'), ''));
  final conteggi = {',': 0, ';': 0, '\t': 0};
  for (final r in righe) {
    for (final sep in conteggi.keys.toList()) {
      conteggi[sep] = conteggi[sep]! + sep.allMatches(r).length;
    }
  }
  return conteggi.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}
