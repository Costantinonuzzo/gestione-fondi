import 'dart:io';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

/// Estratto in italiano con la stessa struttura di un export reale
/// (dicembre 2026); nomi e importi sono inventati.
void main() {
  final csv = File('test/dati/revolut_it_esempio.csv').readAsStringSync();
  const cointestato = 'Mario Rossi & Anna Bianchi';

  group('estratto Revolut in italiano', () {
    final esito = leggiEstrattoRevolut(csv, contiPropri: [cointestato]);

    test('importa le righe COMPLETATO e scarta in sospeso e chiusura', () {
      expect(esito.righeLette, 16);
      expect(esito.scartate.map((s) => s.motivo),
          [MotivoScarto.nonCompletato, MotivoScarto.importoZero]);
      expect(esito.movimenti, hasLength(14));
    });

    test('normalizza i tipi italiani', () {
      expect(esito.movimenti.map((m) => m.riga.tipoRevolut).toSet(),
          {'TRANSFER', 'TOPUP', 'FEE', 'CARD_PAYMENT', 'CARD_CHARGEBACK'});
    });

    test('il canone Metal (Importo 0, Costo 9,99) diventa una sola uscita', () {
      final canone = esito.movimenti.where((m) => m.descrizione == 'Canone piano Metal').toList();
      expect(canone, hasLength(1));
      expect(canone.single.importoCent, -999);
      expect(canone.single.eCommissione, isTrue);
    });

    test('i trasferimenti con il conto cointestato sono giroconti', () {
      final giro = esito.movimenti.where((m) => m.contoProprioCollegato == cointestato).toList();
      expect(giro.map((m) => m.importoCent), [-150000, 420]);
      expect(giro.every((m) => m.tipo == TipoMovimento.giroconto), isTrue);
      expect(giro.every((m) => m.probabileContoCointestato), isTrue);
    });

    test('senza conti propri configurati il cointestato e\' solo segnalato', () {
      final grezzo = leggiEstrattoRevolut(csv);
      final m = grezzo.movimenti.firstWhere((m) => m.importoCent == -150000);
      expect(m.tipo, TipoMovimento.uscita);
      expect(m.probabileContoCointestato, isTrue);
      expect(m.controparte, 'MARIO ROSSI & ANNA BIANCHI');
    });

    test('salvadanaio: il prelievo e\' un giroconto, il pagamento a una persona no', () {
      final pocket = esito.movimenti.where((m) => m.descrizione == 'Prelievo da Pocket');
      expect(pocket.map((m) => m.tipo).toSet(), {TipoMovimento.giroconto});
      final aPersona = esito.movimenti.firstWhere(
          (m) => m.riga.prodottoNormalizzato == ProdottoRevolut.risparmi && m.importoCent == -1500);
      expect(aPersona.tipo, TipoMovimento.uscita);
      expect(aPersona.controparte, 'ANNA BIANCHI');
    });

    test('chargeback = rimborso, controparti riconosciute', () {
      final rimborso = esito.movimenti.firstWhere((m) => m.tipo == TipoMovimento.rimborso);
      expect(rimborso.importoCent, 799);
      expect(rimborso.controparte, 'Google Play Apps');
      expect(esito.movimenti.firstWhere((m) => m.importoCent == 180000).controparte, 'AZIENDA ESEMPIO SPA');
      expect(esito.movimenti.firstWhere((m) => m.importoCent == -3500).controparte, 'Luigi Verdi');
      expect(esito.movimenti.firstWhere((m) => m.importoCent == -420).controparte, 'Bar Centrale');
    });

    test('i saldi di Attuale e Risparmi tornano al centesimo', () {
      for (final (prodotto, inizio, fine) in [
        (ProdottoRevolut.corrente, 0, 20801),
        (ProdottoRevolut.risparmi, 2500, 0),
      ]) {
        final somma = esito.movimenti
            .where((m) => m.riga.prodottoNormalizzato == prodotto)
            .fold<int>(0, (s, m) => s + m.importoCent);
        expect(inizio + somma, fine, reason: prodotto.name);
      }
    });

    test('re-importare lo stesso file non crea doppioni', () {
      final hash = esito.movimenti.map((m) => m.importHash).toSet();
      expect(hash, hasLength(esito.movimenti.length));
      expect(leggiEstrattoRevolut(csv, contiPropri: [cointestato]).nuovi(hash), isEmpty);
    });
  });
}
