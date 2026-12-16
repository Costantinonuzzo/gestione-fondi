import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

const _xmlOggi = '''<?xml version="1.0" encoding="UTF-8"?>
<gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01" xmlns="http://www.ecb.int/vocabulary/2002-08-01/eurofxref">
	<gesmes:subject>Reference rates</gesmes:subject>
	<gesmes:Sender><gesmes:name>European Central Bank</gesmes:name></gesmes:Sender>
	<Cube>
		<Cube time='2026-12-10'>
			<Cube currency='USD' rate='1.0812'/>
			<Cube currency='JPY' rate='168.45'/>
			<Cube currency='GBP' rate='0.8431'/>
			<Cube currency='CHF' rate='0.9312'/>
		</Cube>
	</Cube>
</gesmes:Envelope>''';

const _xml90 = '''<gesmes:Envelope><Cube>
<Cube time="2026-12-09"><Cube currency="USD" rate="1.0790"/><Cube currency="GBP" rate="0.8420"/></Cube>
<Cube time="2026-12-05"><Cube currency="USD" rate="1.0700"/><Cube currency="GBP" rate="0.8400"/><Cube currency="CZK" rate="24.5"/></Cube>
</Cube></gesmes:Envelope>''';

void main() {
  test('legge il file della BCE di oggi: valute, tasso, conversioni', () {
    final t = TabellaCambi.daXmlBce(_xmlOggi, scaricata: DateTime(2026, 12, 10, 17));
    expect(t.giorni, 1);
    expect(t.ultimaData, DateTime(2026, 12, 10));
    expect(t.valute, ['CHF', 'GBP', 'JPY', 'USD']);
    expect(t.tasso('USD', data: DateTime(2026, 12, 10)), 1.0812);
    expect(t.tasso('usd', data: DateTime(2026, 12, 12)), 1.0812); // il sabato vale l'ultimo giorno
    expect(t.tasso('USD', data: DateTime(2026, 12, 9)), isNull); // prima della prima quotazione
    expect(t.tasso('EUR', data: DateTime(2026, 12, 1)), 1);
    expect(t.tasso('XXX', data: DateTime(2026, 12, 10)), isNull);
    expect(t.inEuro(10812, 'USD', data: DateTime(2026, 12, 10)), 10000); // 108,12 $ = 100 €
    expect(t.inValuta(10000, 'JPY', data: DateTime(2026, 12, 10)), 1684500);
    expect(t.inEuro(100, 'XXX', data: DateTime(2026, 12, 10)), isNull);
    expect(t.quotazione('GBP', data: DateTime(2026, 12, 11)), (0.8431, DateTime(2026, 12, 10)));
    expect(t.scaricata, DateTime(2026, 12, 10, 17));
  });

  test('unione di 90 giorni e oggi, taglio dei vecchi, andata e ritorno dal JSON', () {
    final storico = TabellaCambi.daXmlBce(_xml90);
    expect(storico.giorni, 2);
    expect(storico.tasso('USD', data: DateTime(2026, 12, 7)), 1.07); // domenica 7: vale venerdi' 5
    final oggi = TabellaCambi.daXmlBce(_xmlOggi, scaricata: DateTime(2026, 12, 10, 17));
    final tutto = storico.unisci(oggi);
    expect(tutto.giorni, 3);
    expect(tutto.scaricata, DateTime(2026, 12, 10, 17));
    expect(tutto.tasso('USD', data: DateTime(2026, 12, 9)), 1.079);
    expect(tutto.tasso('CZK', data: DateTime(2026, 12, 10)),
        24.5); // dal 5 dicembre, ultimo giorno con la corona
    expect(tutto.soloUltimi(2).giorni, 2);
    expect(tutto.soloUltimi(2).tasso('USD', data: DateTime(2026, 12, 8)), isNull);
    final json = tutto.comeJson();
    final letta = TabellaCambi.daJson(json)!;
    expect(letta.giorni, 3);
    expect(letta.tasso('GBP', data: DateTime(2026, 12, 10)), 0.8431);
    expect(letta.scaricata, DateTime(2026, 12, 10, 17));
    expect(TabellaCambi.daJson('boh'), isNull);
    expect(
        TabellaCambi.daJson({
          'tassi': {'male': 1}
        })!
            .vuota,
        isTrue);
  });

  test('file senza quotazioni: errore; tabella vuota: nessun tasso', () {
    expect(() => TabellaCambi.daXmlBce('<Cube></Cube>'), throwsFormatException);
    final v = TabellaCambi.vuota();
    expect(v.vuota, isTrue);
    expect(v.ultimaData, isNull);
    expect(v.valute, isEmpty);
    expect(v.tasso('USD'), isNull);
    expect(v.unisci(TabellaCambi.daXmlBce(_xmlOggi)).giorni, 1);
  });

  test('cambi di riserva (Frankfurter): un giorno o un periodo, solo in euro', () {
    final giorno = TabellaCambi.daJsonRiserva(
      {
        'amount': 1.0,
        'base': 'EUR',
        'date': '2026-12-15',
        'rates': {'USD': 1.0812, 'JPY': 168.45}
      },
      scaricata: DateTime(2026, 12, 15, 17),
    );
    expect(giorno.giorni, 1);
    expect(giorno.quotazione('usd', data: DateTime(2026, 12, 16)), (1.0812, DateTime(2026, 12, 15)));
    expect(giorno.scaricata, DateTime(2026, 12, 15, 17));

    final periodo = TabellaCambi.daJsonRiserva({
      'base': 'EUR',
      'rates': {
        '2026-12-11': {'USD': 1.07},
        '2026-12-14': {'USD': 1.08, 'GBP': 0.84},
        'rotto': {'USD': 2},
        '2026-12-15': <String, Object>{},
      },
    });
    expect(periodo.giorni, 2);
    expect(periodo.tasso('USD', data: DateTime(2026, 12, 13)), 1.07); // il sabato vale il venerdi'
    expect(periodo.valute, ['GBP', 'USD']);

    expect(
        () => TabellaCambi.daJsonRiserva({
              'base': 'USD',
              'date': '2026-12-15',
              'rates': {'EUR': 0.9}
            }),
        throwsFormatException);
    expect(() => TabellaCambi.daJsonRiserva({'rates': {}}), throwsFormatException);
    expect(() => TabellaCambi.daJsonRiserva('niente'), throwsFormatException);
    expect(urlCambiRiservaDal(DateTime(2026, 9, 7)), 'https://api.frankfurter.dev/v1/2026-09-07..');
  });
}
