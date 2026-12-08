import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

/// Testo in Windows-1252 (come gli export di molte banche italiane).
Uint8List cp1252(String s) => Uint8List.fromList([for (final c in s.codeUnits) c == 0x20AC ? 0x80 : c]);

void main() {
  group('valori', () {
    test('date nei formati delle banche', () {
      expect(leggiDataEstratto('05/12/2026'), DateTime(2026, 12, 5));
      expect(leggiDataEstratto('5-12-26'), DateTime(2026, 12, 5));
      expect(leggiDataEstratto('05.12.2026'), DateTime(2026, 12, 5));
      expect(leggiDataEstratto('2026-12-05'), DateTime(2026, 12, 5));
      expect(leggiDataEstratto('2026/12/05 14:30'), DateTime(2026, 12, 5, 14, 30));
      expect(leggiDataEstratto('2026-12-05T14:30:10.000Z'), DateTime(2026, 12, 5, 14, 30, 10));
      expect(leggiDataEstratto('05 dic 2026'), DateTime(2026, 12, 5));
      expect(leggiDataEstratto('5 dicembre 2026'), DateTime(2026, 12, 5));
      expect(leggiDataEstratto('46361'), DateTime(2026, 12, 5));
      expect(leggiDataEstratto('46361.5'), DateTime(2026, 12, 5, 12));
      expect(leggiDataEstratto('12/25/2026', meseprima: true), DateTime(2026, 12, 25));
      expect(leggiDataEstratto('31/02/2026'), isNull);
      expect(leggiDataEstratto('Saldo iniziale'), isNull);
      expect(leggiDataEstratto('12,50'), isNull);
    });

    test('importi delle celle', () {
      expect(importoDaCella('-1.234,56'), -123456);
      expect(importoDaCella('12,50-'), -1250);
      expect(importoDaCella('EUR 12,50'), 1250);
      expect(importoDaCella('12,50 €'), 1250);
      expect(importoDaCella('-12.5'), -1250);
      expect(importoDaCella('30.000000000000004'), 3000);
      expect(importoDaCella(''), isNull);
      expect(importoDaCella('Pagamento'), isNull);
      expect(importoDaCella('05/12/2026'), isNull);
    });

    test('testo in UTF-8, UTF-16 e Windows-1252', () {
      expect(decodificaTesto(Uint8List.fromList(utf8.encode('﻿Città €'))), 'Città €');
      expect(decodificaTesto(cp1252('Città €')), 'Città €');
      final utf16 = Uint8List.fromList([
        0xFF,
        0xFE,
        for (final c in 'Ciò'.codeUnits) ...[c & 0xFF, c >> 8]
      ]);
      expect(decodificaTesto(utf16), 'Ciò');
    });
  });

  test('accrediti e addebiti separati, intestazione dopo alcune righe, dal piu\' recente', () {
    const csv = 'Intestatario;MARIO ROSSI\n'
        'IBAN;IT00X0000000000000000000000\n'
        'Periodo;01/11/2026 - 30/11/2026\n'
        '\n'
        'Data contabile;Data valuta;Descrizione;Accrediti;Addebiti;Descrizione estesa\n'
        '28/11/2026;28/11/2026;Pagamento POS;;12,50;ESSELUNGA MILANO CARTA ****1234\n'
        '27/11/2026;27/11/2026;Prelievo Bancomat;;100,00;ATM 1234 MILANO\n'
        '27/11/2026;27/11/2026;Bonifico a vostro favore;1.500,00;;AZIENDA ESEMPIO SPA stipendio\n'
        '15/11/2026;15/11/2026;Storno pagamento;8,00;;Rimborso Più Bello Srl\n'
        '10/11/2026;10/11/2026;Giroconto;;200,00;Verso conto deposito\n'
        ';;Saldo finale;;;\n';
    final file = leggiFileEstratto(cp1252(csv));
    expect(file.testo, isNotNull);
    final t = tabellaEstratto(file.righe);
    expect(t.intestazione.first, 'Data contabile');
    final m = indovinaMappatura(t);
    expect(m[CampoEstratto.data], 0);
    expect(m[CampoEstratto.descrizione], 2);
    expect(m[CampoEstratto.entrate], 3);
    expect(m[CampoEstratto.uscite], 4);
    expect(m[CampoEstratto.dettagli], 5);
    expect(m[CampoEstratto.importo], isNull);
    expect(m.completa, isTrue);

    final esito = leggiEstrattoGenerico(t, m);
    expect(esito.scartate, isEmpty);
    expect(esito.movimenti.map((x) => x.importoCent), [-1250, -10000, 150000, 800, -20000]);
    expect(esito.movimenti.map((x) => x.tipo), [
      TipoMovimento.uscita,
      TipoMovimento.uscita,
      TipoMovimento.entrata,
      TipoMovimento.rimborso,
      TipoMovimento.giroconto,
    ]);
    expect(esito.movimenti.first.descrizione, 'Pagamento POS - ESSELUNGA MILANO CARTA ****1234');
    expect(esito.movimenti.first.riga.tipoRevolut, 'CARD_PAYMENT');
    expect(esito.movimenti[1].riga.tipoRevolut, 'ATM');
    expect(esito.movimenti[3].descrizione, contains('Più'));
    // dal piu' recente: i numeri di riga seguono l'ordine dei movimenti
    expect(esito.movimenti.map((x) => x.riga.numeroRiga), [5, 4, 3, 2, 1]);
    expect(esito.movimenti.every((x) => x.importHash.startsWith('csv:')), isTrue);
    expect(esito.movimenti.map((x) => x.importHash).toSet(), hasLength(5));

    // lo stesso file con un'altra mappatura non cambia le impronte
    final senzaDettagli = leggiEstrattoGenerico(t, m.con(CampoEstratto.dettagli, null));
    expect(senzaDettagli.movimenti.first.descrizione, 'Pagamento POS');
    expect(
      senzaDettagli.movimenti.map((x) => x.importHash).toList(),
      esito.movimenti.map((x) => x.importHash).toList(),
    );
  });

  test('separatore dalle prime righe anche con un titolo prima dell\'intestazione', () {
    const csv = 'Elenco movimenti\nData;Descrizione;Importo\n01/12/2026;"Pane, latte";-3,20\n';
    final t = tabellaEstratto(leggiCsv(csv));
    expect(t.intestazione, ['Data', 'Descrizione', 'Importo']);
    expect(leggiEstrattoGenerico(t, indovinaMappatura(t)).movimenti.single.importoCent, -320);
  });

  test('importo con il segno e saldo: saldo di partenza e conto cointestato', () {
    const csv = 'Data Registrazione,Data Valuta,Descrizione,Importo (EUR),Saldo,Divisa\n'
        '2026-11-02,2026-11-02,"PAGAMENTO CARTA SUPERMERCATO, ROMA",-40.00,960.00,EUR\n'
        '2026-11-03,2026-11-03,BONIFICO A MARIO ROSSI & ANNA BIANCHI,-300.00,660.00,EUR\n'
        '2026-11-03,2026-11-03,ADDEBITO SDD ENERGIA,-60.00,600.00,EUR\n';
    final t = tabellaEstratto(leggiFileEstratto(Uint8List.fromList(utf8.encode(csv))).righe);
    final m = indovinaMappatura(t);
    expect(m[CampoEstratto.data], 0);
    expect(m[CampoEstratto.descrizione], 2);
    expect(m[CampoEstratto.importo], 3);
    expect(m[CampoEstratto.saldo], 4);
    expect(m[CampoEstratto.valuta], 5);

    final esito = leggiEstrattoGenerico(t, m, contiPropri: ['Mario Rossi & Anna Bianchi']);
    expect(esito.movimenti.map((x) => x.riga.numeroRiga), [1, 2, 3]);
    expect(esito.movimenti[1].tipo, TipoMovimento.giroconto);
    expect(esito.movimenti[1].contoProprioCollegato, 'Mario Rossi & Anna Bianchi');
    final saldo = saldoPartenza(esito, ProdottoRevolut.corrente)!;
    expect(saldo.saldoCent, 100000);
    expect(saldo.data, DateTime(2026, 11, 2));
  });

  test('dal piu\' recente con lo stesso giorno: l\'ordine si capisce dal saldo', () {
    const csv = 'Data;Descrizione;Importo;Saldo\n'
        '03/11/2026;Terzo;-10,00;70,00\n'
        '03/11/2026;Secondo;-10,00;80,00\n'
        '03/11/2026;Primo;-10,00;90,00\n';
    final t = tabellaEstratto(leggiCsv(csv));
    final esito = leggiEstrattoGenerico(t, indovinaMappatura(t));
    expect(esito.movimenti.map((x) => x.riga.numeroRiga), [3, 2, 1]);
    expect(saldoPartenza(esito, ProdottoRevolut.corrente)!.saldoCent, 10000);
  });

  test('colonna dare/avere, segno invertito e righe non valide', () {
    const csv = 'Data;Causale;Importo;Segno\n'
        '01/12/2026;Spesa;25,00;D\n'
        '02/12/2026;Accredito;100,00;A\n'
        'ieri;Riga rotta;5,00;D\n'
        '03/12/2026;Senza importo;;D\n';
    final t = tabellaEstratto(leggiCsv(csv));
    final m = indovinaMappatura(t);
    expect(m[CampoEstratto.segno], 3);
    expect(m[CampoEstratto.descrizione], 1);
    final esito = leggiEstrattoGenerico(t, m);
    expect(esito.movimenti.map((x) => x.importoCent), [-2500, 10000]);
    expect(esito.scartate.map((s) => s.numeroRiga), [4, 5]);
    expect(esito.scartate.first.dettaglio, 'data "ieri"');

    final invertito = leggiEstrattoGenerico(t, m.con(CampoEstratto.segno, null).conSegnoInvertito(true));
    expect(invertito.movimenti.map((x) => x.importoCent), [-2500, -10000]);
  });

  test('colonne con nomi sconosciuti: si capiscono dal contenuto', () {
    const csv = 'A;B;C;D\n'
        '1;01/12/2026;Supermercato sotto casa;-25,30\n'
        '2;02/12/2026;Stipendio di dicembre;1.800,00\n';
    final t = tabellaEstratto(leggiCsv(csv));
    final m = indovinaMappatura(t);
    expect(m[CampoEstratto.data], 1);
    expect(m[CampoEstratto.importo], 3);
    expect(m[CampoEstratto.descrizione], 2);
  });

  test('mappatura: una colonna ha un solo ruolo, importo e entrate/uscite si escludono, json', () {
    var m = const MappaturaEstratto({CampoEstratto.data: 0, CampoEstratto.importo: 2});
    m = m.con(CampoEstratto.descrizione, 2);
    expect(m[CampoEstratto.importo], isNull);
    expect(m.mancanti, ['l\'importo']);
    m = m.con(CampoEstratto.entrate, 3).con(CampoEstratto.uscite, 4);
    expect(m.completa, isTrue);
    m = m.con(CampoEstratto.importo, 5);
    expect(m[CampoEstratto.entrate], isNull);
    expect(m[CampoEstratto.uscite], isNull);
    final j = jsonDecode(jsonEncode(m.conSegnoInvertito(true).comeJson())) as Map<String, Object?>;
    expect(MappaturaEstratto.daJson(j), m.conSegnoInvertito(true));
    expect(improntaIntestazione(['Data', 'Importo']), improntaIntestazione([' data ', 'IMPORTO']));
  });

  test('file Excel (.xlsx) e tabella HTML', () {
    final f = Foglio('Movimenti')
      ..riga([const Cella.testo('Estratto conto')])
      ..vuota()
      ..riga(
          [const Cella.testo('Data operazione'), const Cella.testo('Dettagli'), const Cella.testo('Importo')])
      ..riga([Cella.data(DateTime(2026, 12, 5)), const Cella.testo('Farmacia & Co'), Cella.euro(-1990)])
      ..riga([Cella.data(DateTime(2026, 12, 6)), const Cella.testo('Rimborso spese'), Cella.euro(4000)]);
    final xlsx = creaXlsx([f], comprimi: ZLibEncoder(raw: true).convert);
    final file = leggiFileEstratto(xlsx, decomprimi: ZLibDecoder(raw: true).convert);
    expect(file.testo, isNull);
    final t = tabellaEstratto(file.righe);
    expect(t.intestazione, ['Data operazione', 'Dettagli', 'Importo']);
    final esito = leggiEstrattoGenerico(t, indovinaMappatura(t));
    expect(esito.movimenti.map((x) => (x.data, x.descrizione, x.importoCent)), [
      (DateTime(2026, 12, 5), 'Farmacia & Co', -1990),
      (DateTime(2026, 12, 6), 'Rimborso spese', 4000),
    ]);

    const html =
        '<html><body><table><tr><th>Data</th><th>Descrizione</th><th>Uscite</th><th>Entrate</th></tr>'
        '<tr><td>05/12/2026</td><td>Pane &amp; latte<br>Forno</td><td>3,20</td><td></td></tr>'
        '<tr><td>06/12/2026</td><td>Bonifico</td><td></td><td>50,00</td></tr></table></body></html>';
    final daHtml = leggiFileEstratto(Uint8List.fromList(utf8.encode(html)));
    final th = tabellaEstratto(daHtml.righe);
    final eh = leggiEstrattoGenerico(th, indovinaMappatura(th));
    expect(eh.movimenti.map((x) => (x.descrizione, x.importoCent)),
        [('Pane & latte Forno', -320), ('Bonifico', 5000)]);

    expect(
      () => leggiFileEstratto(Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0, 0, 0])),
      throwsA(isA<FileEstrattoNonLeggibile>()),
    );
  });

  test('estratto Revolut esportato in Excel', () {
    final f = Foglio('Revolut')
      ..riga([
        for (final c in ['Type', 'Product', 'Started Date', 'Completed Date', 'Description', 'Amount', 'Fee'])
          Cella.testo(c),
        for (final c in ['Currency', 'State', 'Balance']) Cella.testo(c),
      ])
      ..riga([
        const Cella.testo('CARD_PAYMENT'),
        const Cella.testo('Current'),
        Cella.data(DateTime(2026, 12, 5)),
        Cella.data(DateTime(2026, 12, 6)),
        const Cella.testo('Esselunga'),
        const Cella.numero(-12.5),
        const Cella.numero(0),
        const Cella.testo('EUR'),
        const Cella.testo('COMPLETED'),
        const Cella.numero(487.5),
      ]);
    final righe = leggiFileEstratto(creaXlsx([f])).righe;
    final esito = leggiRigheRevolut(righe);
    expect(esito.movimenti.single.importoCent, -1250);
    expect(esito.movimenti.single.data, DateTime(2026, 12, 5));
    expect(esito.movimenti.single.riga.saldoCent, 48750);
  });
}
