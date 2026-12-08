import 'dart:convert';
import 'dart:io';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

Resoconto _esempio({required DateTime da, required DateTime a}) {
  final righe = <RigaResoconto>[];
  for (var m = DateTime(da.year, da.month); !m.isAfter(a); m = DateTime(m.year, m.month + 1)) {
    righe.addAll([
      RigaResoconto(
        data: DateTime(m.year, m.month, 27),
        tipo: 'entrata',
        importoCent: 180000 + m.month * 1000,
        descrizione: 'AZIENDA ESEMPIO SPA',
        categoria: const ['Lavoro e reddito', 'Lavoro dipendente', 'Stipendio'],
      ),
      RigaResoconto(
        data: DateTime(m.year, m.month, 2),
        tipo: 'uscita',
        importoCent: -65000,
        descrizione: 'Affitto',
        categoria: const ['Casa', 'Abitazione', 'Affitto'],
      ),
      RigaResoconto(
        data: DateTime(m.year, m.month, 10),
        tipo: 'uscita',
        importoCent: -(30000 + m.month * 1500),
        descrizione: 'Supermercato Esempio',
        categoria: const ['Alimentari', 'Spesa', 'Supermercato'],
      ),
      RigaResoconto(
        data: DateTime(m.year, m.month, 15),
        tipo: 'uscita',
        importoCent: -4590,
        descrizione: 'Ristorante (cena) con un nome molto molto lungo che non ci sta nella colonna',
        categoria: const ['Ristorazione', 'Pasti fuori', 'Ristorante'],
      ),
      RigaResoconto(
        data: DateTime(m.year, m.month, 20),
        tipo: 'uscita',
        importoCent: -20000,
        descrizione: 'Giroconto risparmi',
        categoria: const ['Risparmio', 'Accantonamenti', 'Fondo emergenze'],
        contaComeSpesa: false,
      ),
    ]);
  }
  righe.add(
    RigaResoconto(
      data: DateTime(a.year, a.month, 5),
      tipo: 'uscita',
      importoCent: -39900,
      descrizione: 'Lavatrice',
      categoria: const ['Casa', 'Arredamento', 'Elettrodomestici'],
    ),
  );
  return Resoconto(da: da, a: a, spazio: 'Tutti gli spazi', righe: righe, creato: DateTime(2026, 12, 9, 8));
}

void main() {
  test('titolo del resoconto', () {
    expect(titoloResoconto(DateTime(2026, 11), DateTime(2026, 11, 30)), 'Resoconto di novembre 2026');
    expect(titoloResoconto(DateTime(2026), DateTime(2026, 12, 31)), 'Resoconto del 2026');
    expect(titoloResoconto(DateTime(2026), DateTime(2026, 3, 31)), 'Resoconto da gen 2026 a mar 2026');
  });

  test('testo: larghezze e accorciamento', () {
    expect(larghezzaTesto('ab', 10), closeTo(11.12, 0.001));
    expect(larghezzaTesto('à', 10), larghezzaTesto('a', 10));
    final corto = accorciaTesto('Una descrizione lunghissima', 60, 10);
    expect(corto, endsWith('…'));
    expect(larghezzaTesto(corto, 10), lessThanOrEqualTo(60));
  });

  test('PDF valido: tabella xref, pagine, accenti in WinAnsi', () {
    final r = _esempio(da: DateTime(2026), a: DateTime(2026, 12, 31));
    final byte = creaResocontoPdf(r);
    final testo = latin1.decode(byte);
    expect(testo, startsWith('%PDF-1.4'));
    expect(testo.trimRight(), endsWith('%%EOF'));
    // ogni voce della xref punta all'inizio del suo oggetto
    final inizio = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(testo)!.group(1)!);
    final xref = testo.substring(inizio).split('\n');
    expect(xref.first, 'xref');
    final n = int.parse(xref[1].split(' ')[1]);
    for (var i = 1; i < n; i++) {
      final pos = int.parse(xref[2 + i].substring(0, 10));
      expect(testo.substring(pos), startsWith('$i 0 obj'));
    }
    expect(testo, contains('/Count '));
    expect(testo, contains(r'(Ti \350 rimasto il'));
    expect(testo, contains(r'\200)')); // il simbolo dell'euro
    expect(testo, contains('Mese per mese'));
    expect(testo, contains('Pagina 1 di '));

    final file = Platform.environment['RESOCONTO_PDF'];
    if (file != null) {
      File(file).writeAsBytesSync(byte);
      File(file.replaceFirst('.pdf', '_mese.pdf')).writeAsBytesSync(creaResocontoPdf(
          _esempio(da: DateTime(2026, 11), a: DateTime(2026, 11, 30)),
          comprimi: zlib.encode));
    }
  });

  test('un mese solo: niente grafico mese per mese', () {
    final r = _esempio(da: DateTime(2026, 11), a: DateTime(2026, 11, 30));
    final testo = latin1.decode(creaResocontoPdf(r));
    expect(testo, isNot(contains('Mese per mese')));
    expect(testo, contains('Resoconto di novembre 2026'));
  });
}
