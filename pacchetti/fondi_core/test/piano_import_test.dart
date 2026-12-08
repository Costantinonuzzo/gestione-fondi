import 'dart:io';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final csv = File('test/dati/revolut_it_esempio.csv').readAsStringSync();
  final esito = leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']);
  const personale = DestinazioneConto(accountId: 'conto-personale', spaceId: 'spazio-personale');
  const salvadanaio = DestinazioneConto(accountId: 'conto-salvadanaio', spaceId: 'spazio-personale');

  test('gli id delle categorie coincidono con quelli del seed SQL', () {
    // valore calcolato da strumenti/genera_seed_categorie.py
    expect(idCategoria(CategoriePredefinite.daCategorizzare), '45580761-dcd5-53ef-955a-28c30d1c9dd9');
    final seed = File('../../supabase/seed/categorie.sql').readAsStringSync();
    for (final chiave in [
      CategoriePredefinite.daCategorizzare,
      CategoriePredefinite.entrataVaria,
      CategoriePredefinite.canoneConto,
      CategoriePredefinite.commissioniBonifico,
      CategoriePredefinite.commissioniPrelievo,
      CategoriePredefinite.commissioniCambio,
    ]) {
      expect(seed, contains("('${idCategoria(chiave)}', null, "), reason: chiave);
      expect(seed, contains("'$chiave'"), reason: chiave);
    }
  });

  test('prepara movimenti, split e batch per conto', () {
    var n = 0;
    final piano = pianificaImport(
      esito: esito,
      destinazioni: {ProdottoRevolut.corrente: personale, ProdottoRevolut.risparmi: salvadanaio},
      hashEsistenti: {},
      utenteId: 'utente-1',
      nomeFile: 'estratto.csv',
      contiPersonali: {'conto-personale', 'conto-salvadanaio'},
      nuovoId: () => 'id-${n++}',
    );
    expect(piano.movimenti, hasLength(14));
    expect(piano.batch.map((b) => b['account_id']), ['conto-personale', 'conto-salvadanaio']);
    expect(piano.batch.map((b) => b['importati']), [12, 2]);

    final giro = piano.movimenti.where((m) => m.valori['tipo'] == 'giroconto').toList();
    expect(giro.every((m) => m.split.isEmpty), isTrue);
    final altri = piano.movimenti.where((m) => m.valori['tipo'] != 'giroconto');
    for (final m in altri) {
      expect(m.split.single['importo_cent'], m.valori['importo_cent']);
      expect(m.split.single['transaction_id'], m.valori['id']);
    }

    final canone = piano.movimenti.firstWhere((m) => m.valori['descrizione'] == 'Canone piano Metal');
    expect(canone.split.single['category_id'], idCategoria(CategoriePredefinite.canoneConto));
    final stipendio = piano.movimenti.firstWhere((m) => m.valori['importo_cent'] == 180000);
    expect(stipendio.valori['descrizione'], 'AZIENDA ESEMPIO SPA');
    expect(stipendio.valori['note'], 'Pagamento da AZIENDA ESEMPIO SPA');
    expect(stipendio.valori['data'], '2026-11-03');
    expect(stipendio.valori['pagato_da'], 'utente-1');
    expect(stipendio.split.single['category_id'], idCategoria(CategoriePredefinite.entrataVaria));
  });

  test('salta i movimenti gia\' importati e quelli senza conto', () {
    final tutti = esito.movimenti.map((m) => m.importHash).toSet();
    final piano = pianificaImport(
      esito: esito,
      destinazioni: {ProdottoRevolut.corrente: personale},
      hashEsistenti: tutti.take(5).toSet(),
      utenteId: 'u',
      nomeFile: 'f.csv',
    );
    expect(piano.senzaConto, 2);
    expect(piano.giaPresenti, 5);
    expect(piano.movimenti, hasLength(14 - 2 - 5));
    expect(piano.movimenti.every((m) => m.valori['pagato_da'] == null), isTrue);
  });

  test('saldo di partenza: partenza + movimenti = saldo finale della banca', () {
    final attuale = saldoPartenza(esito, ProdottoRevolut.corrente)!;
    expect(attuale.saldoCent, 0);
    expect(attuale.dataTesto, '2026-11-01');
    final risparmi = saldoPartenza(esito, ProdottoRevolut.risparmi)!;
    expect(risparmi.saldoCent, 2500);

    final piano = pianificaImport(
      esito: esito,
      destinazioni: {ProdottoRevolut.corrente: personale, ProdottoRevolut.risparmi: salvadanaio},
      hashEsistenti: {},
      utenteId: 'utente-1',
      nomeFile: 'estratto.csv',
    );
    int somma(String conto) => piano.movimenti
        .where((m) => m.valori['account_id'] == conto)
        .fold(0, (t, m) => t + (m.valori['importo_cent'] as int));
    expect(attuale.saldoCent + somma('conto-personale'), 20801);
    expect(risparmi.saldoCent + somma('conto-salvadanaio'), 0);
    expect(saldoPartenza(esito, ProdottoRevolut.deposito), isNull);
  });
}
