import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  group('centesimiDaTesto', () {
    final casi = {
      '-85.40': -8540,
      '85,4': 8540,
      '1500.00': 150000,
      '1,234.56': 123456,
      '1.234,56': 123456,
      '-1.234.567,89': -123456789,
      '€ 12': 1200,
      '+3.00': 300,
      '(7,25)': -725,
      '0.01': 1,
      '1.234': 123400,
      ' 42 ': 4200,
    };
    casi.forEach((testo, atteso) {
      test('"$testo" -> $atteso', () => expect(centesimiDaTesto(testo), atteso));
    });

    test('rifiuta testo non valido', () {
      for (final s in ['', 'abc', '1.2345', '12a,00']) {
        expect(() => centesimiDaTesto(s), throwsFormatException, reason: s);
      }
    });

    test('nessun errore di arrotondamento sommando 0,10 dieci volte', () {
      final somma = List.filled(10, '0.10').map(centesimiDaTesto).reduce((a, b) => a + b);
      expect(somma, 100);
    });
  });

  test('formattaEuro in stile italiano', () {
    expect(formattaEuro(123456), '1.234,56 €');
    expect(formattaEuro(-8540), '-85,40 €');
    expect(formattaEuro(5), '0,05 €');
    expect(formattaEuro(100000000), '1.000.000,00 €');
  });

  test('leggiCsv gestisce virgolette, separatori e a capo', () {
    final r = leggiCsv('a,b,c\r\n1,"due, tre","con ""virgolette"""\n"multi\nriga",x,\n');
    expect(r, [
      ['a', 'b', 'c'],
      ['1', 'due, tre', 'con "virgolette"'],
      ['multi\nriga', 'x', ''],
    ]);
    expect(leggiCsv('﻿a;b\n1,5;2')[1], ['1,5', '2']);
  });

  test('importi scritti a mano: la virgola e\' sempre decimale', () {
    expect(centesimiDigitati('12,50'), 1250);
    expect(centesimiDigitati('1.234'), 123400);
    expect(centesimiDigitati('1.234,56'), 123456);
    expect(centesimiDigitati('250000'), 25000000);
    expect(centesimiDigitati('-3,5'), -350);
    expect(() => centesimiDigitati('12,345'), throwsFormatException);
    expect(() => centesimiDigitati('1,2345'), throwsFormatException);
    // gli estratti conto continuano a leggere "1,234" come migliaia
    expect(centesimiDaTesto('1,234'), 123400);
  });
}
