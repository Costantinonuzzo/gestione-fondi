import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

/// Legge un zip (quello prodotto da creaZip) per controllarne il contenuto.
Map<String, String> leggiZip(Uint8List zip) {
  final d = ByteData.sublistView(zip);
  var fine = zip.length - 22;
  while (d.getUint32(fine, Endian.little) != 0x06054b50) {
    fine--;
  }
  final voci = d.getUint16(fine + 10, Endian.little);
  var p = d.getUint32(fine + 16, Endian.little);
  final out = <String, String>{};
  for (var i = 0; i < voci; i++) {
    expect(d.getUint32(p, Endian.little), 0x02014b50);
    final metodo = d.getUint16(p + 10, Endian.little);
    final crc = d.getUint32(p + 16, Endian.little);
    final compressa = d.getUint32(p + 20, Endian.little);
    final lunghezzaNome = d.getUint16(p + 28, Endian.little);
    final locale = d.getUint32(p + 42, Endian.little);
    final nome = utf8.decode(zip.sublist(p + 46, p + 46 + lunghezzaNome));
    final inizio =
        locale + 30 + d.getUint16(locale + 26, Endian.little) + d.getUint16(locale + 28, Endian.little);
    final dati = zip.sublist(inizio, inizio + compressa);
    final chiari = metodo == 8 ? ZLibDecoder(raw: true).convert(dati) : dati;
    expect(crc32(chiari), crc, reason: nome);
    out[nome] = utf8.decode(chiari);
    p += 46 + lunghezzaNome;
  }
  return out;
}

void main() {
  const stipendio = ['Lavoro dipendente', 'Retribuzione', 'Stipendio'];
  const affitto = ['Casa', 'Abitazione', 'Affitto'];
  const supermercato = ['Alimentari', 'Spesa', 'Supermercato'];
  final righe = [
    RigaResoconto(data: DateTime(2026, 9, 30), tipo: 'uscita', importoCent: -5000, categoria: supermercato),
    RigaResoconto(
      data: DateTime(2026, 10, 1),
      tipo: 'entrata',
      importoCent: 180000,
      categoria: stipendio,
      descrizione: 'Stipendio ottobre',
    ),
    RigaResoconto(
      data: DateTime(2026, 10, 5),
      tipo: 'uscita',
      importoCent: -65000,
      categoria: affitto,
      scadenza: 'Affitto',
    ),
    RigaResoconto(data: DateTime(2026, 10, 9), tipo: 'uscita', importoCent: -12000, categoria: supermercato),
    RigaResoconto(
      data: DateTime(2026, 10, 10),
      tipo: 'uscita',
      importoCent: -10000,
      categoria: ['Risparmio e investimenti', 'Accantonamenti', 'PAC'],
      contaComeSpesa: false,
    ),
    RigaResoconto(data: DateTime(2026, 10, 11), tipo: 'giroconto', importoCent: -20000),
    RigaResoconto(data: DateTime(2026, 11, 1), tipo: 'entrata', importoCent: 180000, categoria: stipendio),
    RigaResoconto(data: DateTime(2026, 11, 5), tipo: 'uscita', importoCent: -65000, categoria: affitto),
    RigaResoconto(data: DateTime(2026, 11, 7), tipo: 'rimborso', importoCent: 2000, categoria: supermercato),
    RigaResoconto(
        data: DateTime(2026, 11, 20),
        tipo: 'uscita',
        importoCent: -3000,
        descrizione: 'Contanti <amici> & "co"'),
    RigaResoconto(
      data: DateTime(2026, 12, 3),
      tipo: 'uscita',
      importoCent: -1399,
      categoria: ['Abbonamenti', 'Streaming', 'Film e serie TV'],
    ),
    RigaResoconto(data: DateTime(2026, 12, 9), tipo: 'uscita', importoCent: -99999, categoria: affitto),
  ];
  final r = Resoconto(
    da: DateTime(2026, 10, 1),
    a: DateTime(2026, 12, 8),
    spazio: 'Coppia',
    righe: righe,
    creato: DateTime(2026, 12, 8),
    scadenze: const [
      ScadenzaResoconto(
        settore: 'Casa, affitto e mutuo',
        nome: 'Affitto',
        voce: 'Affitto',
        frequenza: 'Ogni mese, il giorno 5',
        importoCent: -65000,
        mensileCent: -65000,
      ),
    ],
  );

  test('periodo, mesi e totali come nel cruscotto', () {
    expect(r.righe, hasLength(10), reason: 'fuori periodo esclusi');
    expect(r.mesi, [DateTime(2026, 10), DateTime(2026, 11), DateTime(2026, 12)]);
    expect(r.totale.entrate, 360000);
    expect(r.totale.spese, 65000 + 12000 + 65000 - 2000 + 3000 + 1399);
    expect(r.totale.accantonato, 10000);
    expect(r.totale.uscite, r.totale.spese + 10000);
    expect(r.totale.saldo, 360000 - r.totale.uscite);
    expect(r.totaliPerMese[1].spese, 65000 - 2000 + 3000);
    expect(r.totaliPerMese[2].entrate, 0);
  });

  test('spese per categoria: rimborsi sottratti, senza categoria a parte', () {
    final macro = r.perCategoria(entrate: false, livello: 1);
    expect([
      for (final m in macro) (m.percorso.first, m.totale)
    ], [
      ('Casa', 130000),
      ('Alimentari', 10000),
      (senzaCategoria, 3000),
      ('Abbonamenti', 1399),
    ]);
    expect(macro.first.perMese, [65000, 65000, 0]);
    final dettaglio = r.perCategoria(entrate: false);
    expect(dettaglio.first.percorso, affitto);
    expect(dettaglio[2].percorso, [senzaCategoria, '', '']);
    final entrate = r.perCategoria(entrate: true);
    expect(entrate.single.totale, 360000);
  });

  test('periodo: mese in corso compreso oppure solo mesi chiusi', () {
    final oggi = DateTime(2026, 12, 8);
    expect(periodoResoconto(1, oggi: oggi), (DateTime(2026, 12), DateTime(2026, 12, 8)));
    expect(periodoResoconto(3, oggi: oggi), (DateTime(2026, 10), DateTime(2026, 12, 8)));
    expect(periodoResoconto(12, oggi: oggi), (DateTime(2026, 1), DateTime(2026, 12, 8)));
    expect(periodoResoconto(1, oggi: oggi, meseInCorso: false), (DateTime(2026, 11), DateTime(2026, 11, 30)));
    expect(
      periodoResoconto(6, oggi: DateTime(2027, 2, 1), meseInCorso: false),
      (DateTime(2026, 8), DateTime(2027, 1, 31)),
    );
  });

  test('crc32 standard', () {
    expect(crc32(utf8.encode('The quick brown fox jumps over the lazy dog')), 0x414FA339);
    expect(colonna(0), 'A');
    expect(colonna(25), 'Z');
    expect(colonna(26), 'AA');
    expect(seriale(DateTime(2026, 12, 8)), 46364);
  });

  for (final compresso in [false, true]) {
    test('file Excel ${compresso ? 'compresso' : 'non compresso'} con tutti i fogli', () {
      final xlsx = creaResocontoXlsx(r, comprimi: compresso ? ZLibEncoder(raw: true).convert : null);
      final file = leggiZip(xlsx);
      expect(
        file.keys,
        containsAll([
          '[Content_Types].xml',
          'xl/workbook.xml',
          'xl/styles.xml',
          for (var i = 1; i <= 6; i++) 'xl/worksheets/sheet$i.xml',
        ]),
      );
      final workbook = file['xl/workbook.xml']!;
      for (final nome in [
        'Riepilogo',
        'Spese per categoria',
        'Spese in dettaglio',
        'Entrate',
        'Movimenti',
        'Scadenze',
      ]) {
        expect(workbook, contains('name="$nome"'));
      }
      expect(file['xl/worksheets/sheet1.xml'], contains('Resoconto di Gestione Fondi'));
      // caratteri speciali protetti
      expect(file['xl/worksheets/sheet5.xml'], contains('Contanti &lt;amici&gt; &amp; &quot;co&quot;'));
      // importi in euro, date come numero di serie
      expect(file['xl/worksheets/sheet5.xml'], contains('<v>-13.99</v>'));
      expect(file['xl/worksheets/sheet5.xml'], contains('<v>${seriale(DateTime(2026, 12, 3))}</v>'));
      if (Platform.environment['RESOCONTO_DI_PROVA'] case final percorso?) {
        File(percorso).writeAsBytesSync(xlsx);
      }
    });
  }
}
