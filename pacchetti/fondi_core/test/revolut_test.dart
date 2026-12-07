import 'dart:io';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final csv = File('test/dati/revolut_esempio.csv').readAsStringSync();

  group('estratto conto Revolut di esempio', () {
    final esito = leggiEstrattoRevolut(csv);

    test('legge tutte le righe e scarta in sospeso e annullate', () {
      expect(esito.righeLette, 13);
      expect(esito.scartate.map((s) => s.motivo),
          [MotivoScarto.nonCompletato, MotivoScarto.nonCompletato]);
      // 11 righe completate + 2 commissioni separate
      expect(esito.movimenti, hasLength(13));
    });

    test('classifica i tipi di movimento', () {
      TipoMovimento tipoDi(String descr) =>
          esito.movimenti.firstWhere((m) => m.descrizione == descr && !m.eCommissione).tipo;
      expect(tipoDi('Versamento da Marco'), TipoMovimento.entrata);
      expect(tipoDi('Affitto novembre, via Roma 1'), TipoMovimento.uscita);
      expect(tipoDi('To pocket EUR Vacanze'), TipoMovimento.giroconto);
      expect(tipoDi('From EUR Current'), TipoMovimento.giroconto);
      expect(tipoDi('Exchanged to USD'), TipoMovimento.giroconto);
      expect(tipoDi('Cash at Bancomat'), TipoMovimento.uscita);
      final rimborso = esito.movimenti.firstWhere((m) => m.tipo == TipoMovimento.rimborso);
      expect(rimborso.importoCent, 2000);
      expect(esito.movimenti.where((m) => m.versoSalvadanaio), hasLength(2));
    });

    test('le commissioni diventano movimenti separati in uscita', () {
      final commissioni = esito.movimenti.where((m) => m.eCommissione).toList();
      expect(commissioni.map((m) => m.importoCent), [-50, -100]);
      expect(commissioni.every((m) => m.tipo == TipoMovimento.uscita), isTrue);
    });

    test('il saldo finale torna al centesimo', () {
      final conto = esito.movimenti.where((m) => m.riga.prodotto == 'Current');
      final somma = conto.fold<int>(0, (s, m) => s + m.importoCent);
      // saldo prima del primo movimento: 2500,00 - 1500,00 = 1000,00
      expect(100000 + somma, 261210);
    });

    test('due pizze identiche restano due movimenti distinti', () {
      final pizze = esito.movimenti.where((m) => m.descrizione == 'Pizzeria Da Gino').toList();
      expect(pizze, hasLength(2));
      expect(pizze[0].importHash, isNot(pizze[1].importHash));
    });

    test('ogni hash e\' unico e re-importare lo stesso file non aggiunge nulla', () {
      final hash = esito.movimenti.map((m) => m.importHash).toSet();
      expect(hash, hasLength(esito.movimenti.length));
      final secondo = leggiEstrattoRevolut(csv);
      expect(secondo.nuovi(hash), isEmpty);
    });

    test('un export successivo che si sovrappone porta solo i movimenti nuovi', () {
      final gia = esito.movimenti.map((m) => m.importHash).toSet();
      final righe = csv.trim().split('\n');
      final successivo = [
        righe.first,
        ...righe.sublist(10, 12), // rimborso e prelievo, gia' importati
        'CARD_PAYMENT,Current,2026-11-25 09:00:00,2026-11-25 09:01:00,Farmacia Centrale,-12.30,0.00,EUR,COMPLETED,2599.80',
      ].join('\n');
      final nuovi = leggiEstrattoRevolut(successivo).nuovi(gia);
      expect(nuovi.map((m) => m.descrizione), ['Farmacia Centrale']);
    });
  });

  test('accetta intestazioni italiane, punto e virgola e virgola decimale', () {
    const testo = 'Tipo;Prodotto;Data di inizio;Data di completamento;Descrizione;Importo;Commissione;Valuta;Stato;Saldo\n'
        'CARD_PAYMENT;Corrente;03/11/2026 18:22;04/11/2026 07:01;Esselunga;-85,40;0,00;EUR;COMPLETED;3.914,60\n';
    final esito = leggiEstrattoRevolut(testo);
    expect(esito.movimenti.single.importoCent, -8540);
    expect(esito.movimenti.single.data, DateTime(2026, 11, 3, 18, 22));
    expect(esito.movimenti.single.riga.saldoCent, 391460);
  });

  test('segnala un file che non e\' un estratto Revolut', () {
    expect(() => leggiEstrattoRevolut('Data,Causale,Euro\n01/11/2026,x,1\n'),
        throwsA(isA<FormatoRevolutNonRiconosciuto>()));
  });

  test('una riga con importo illeggibile e\' scartata, non blocca l\'import', () {
    final esito = leggiEstrattoRevolut(
        'Type,Product,Started Date,Completed Date,Description,Amount,Fee,Currency,State,Balance\n'
        'CARD_PAYMENT,Current,2026-11-03 10:00:00,,Bar,abc,0,EUR,COMPLETED,1\n'
        'CARD_PAYMENT,Current,2026-11-03 11:00:00,,Bar,-1.20,0,EUR,COMPLETED,0\n');
    expect(esito.scartate.single.motivo, MotivoScarto.rigaNonValida);
    expect(esito.movimenti.single.importoCent, -120);
  });
}
