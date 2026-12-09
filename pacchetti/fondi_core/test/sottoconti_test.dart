import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

Map<String, dynamic> tx({
  required String ref,
  String amount = '100.00',
  String indicatore = 'DBIT',
  String? creditor,
  String? debtor,
  List<String>? info,
  String data = '2026-12-05',
}) =>
    {
      'entry_reference': ref,
      'transaction_amount': {'currency': 'EUR', 'amount': amount},
      'credit_debit_indicator': indicatore,
      'status': 'BOOK',
      'booking_date': data,
      'value_date': data,
      'creditor': creditor == null ? null : {'name': creditor},
      'debtor': debtor == null ? null : {'name': debtor},
      'remittance_information': info,
    };

void main() {
  final deposito = Sottoconto(
    accountId: 'deposito',
    spaceId: 'spazio',
    contoPadreId: 'revolut',
    tipo: 'risparmio',
    nome: 'Conto deposito',
    dal: DateTime(2026, 12, 1),
    personale: true,
  );
  const salvadanaio = Sottoconto(
    accountId: 'salvadanaio',
    spaceId: 'spazio',
    contoPadreId: 'revolut',
    tipo: 'salvadanaio',
    nome: 'Salvadanaio',
  );

  Sottoconto? trova(String descrizione,
          {String conto = 'revolut',
          DateTime? data,
          List<Sottoconto>? sottoconti,
          List<RegolaSottoconto> regole = const []}) =>
      sottocontoDelMovimento(
        accountId: conto,
        data: data ?? DateTime(2026, 12, 5),
        descrizione: descrizione,
        sottoconti: sottoconti ?? [deposito, salvadanaio],
        regole: regole,
      );

  test('parole di Revolut: salvadanaio e conto deposito, solo dal conto principale', () {
    expect(trova('To pocket Vacanze')?.accountId, 'salvadanaio');
    expect(trova('Prelievo da Pocket')?.accountId, 'salvadanaio');
    expect(trova('Al conto deposito')?.accountId, 'deposito');
    expect(trova('To Instant Access Savings')?.accountId, 'deposito');
    expect(trova('Esselunga'), isNull);
    expect(trova('Al conto deposito', conto: 'cointestato'), isNull);
    // senza un salvadanaio collegato, i Pocket non finiscono nel conto deposito
    expect(trova('To pocket Vacanze', sottoconti: [deposito]), isNull);
    // prima del saldo di partenza del deposito: e' gia' nel saldo
    expect(trova('Al conto deposito', data: DateTime(2026, 11, 30)), isNull);
  });

  test('regole imparate: vincono sulle parole e leggono la riga della tabella rules', () {
    final regola = RegolaSottoconto(
      id: 'r1',
      spaceId: 'spazio',
      contoPadreId: 'revolut',
      sottocontoId: 'deposito',
      testi: ['Trasferimento verso EUR Flessibile'],
      nome: 'Conto deposito',
    );
    final letta = RegolaSottoconto.daRiga(regola.comeRiga())!;
    expect(letta.sottocontoId, 'deposito');
    expect(letta.contoPadreId, 'revolut');
    expect(letta.testi, ['trasferimento verso eur flessibile']);
    expect(Regola.daRiga(regola.comeRiga()), isNull, reason: 'non e\' una regola di categoria');
    expect(RegolaSottoconto.daRiga({'id': 'x', 'space_id': 's', 'condizioni': '{}', 'azioni': '{}'}), isNull);

    expect(trova('Trasferimento verso EUR flessibile', regole: [letta])?.accountId, 'deposito');
    expect(trova('Trasferimento verso EUR flessibile'), isNull);
    expect(trova('Trasferimento verso EUR flessibile', conto: 'altro', regole: [letta]), isNull);
  });

  test('import dalla banca: l\'altra gamba nel conto deposito, non in un conto gia\' importato', () {
    final esito = leggiMovimentiBanca([
      tx(ref: 'D1', amount: '300.00', info: ['Al conto deposito']),
      tx(ref: 'D2', amount: '50.00', indicatore: 'CRDT', info: ['Dal conto deposito']),
      tx(ref: 'D3', amount: '20.00', info: ['To pocket Vacanze']),
      tx(ref: 'D4', amount: '12.00', creditor: 'Bar Sport', info: ['Bar Sport']),
    ]);
    const conto = DestinazioneConto(accountId: 'revolut', spaceId: 'spazio');
    var n = 0;
    final piano = pianificaImport(
      esito: esito,
      destinazioni: {ProdottoRevolut.corrente: conto},
      hashEsistenti: {},
      utenteId: 'u',
      nomeFile: 'banca',
      formato: 'psd2',
      nuovoId: () => 'id-${n++}',
      sottoconti: [deposito],
    );
    final m = piano.movimenti;
    expect(m.map((x) => (x.valori['account_id'], x.valori['tipo'], x.valori['importo_cent'])), [
      ('revolut', 'giroconto', -30000),
      ('deposito', 'giroconto', 30000),
      ('revolut', 'giroconto', 5000),
      ('deposito', 'giroconto', -5000),
      ('revolut', 'giroconto', -2000), // Pocket: giroconto ma senza salvadanaio collegato
      ('revolut', 'uscita', -1200),
    ]);
    expect(m[1].valori['giroconto_id'], m[0].valori['giroconto_id']);
    expect(m[0].valori['giroconto_id'], isNotNull);
    expect(m[1].valori['import_hash'], isNull);
    expect(m[1].valori['pagato_da'], 'u');
    expect(m[1].split, isEmpty);
    expect(m[0].split, isEmpty);
    expect(piano.batch.single['importati'], 4);

    // il salvadanaio riceve i suoi movimenti dallo stesso estratto: niente doppioni
    final doppio = pianificaImport(
      esito: esito,
      destinazioni: {
        ProdottoRevolut.corrente: conto,
        ProdottoRevolut.risparmi: const DestinazioneConto(accountId: 'salvadanaio', spaceId: 'spazio'),
      },
      hashEsistenti: {},
      utenteId: 'u',
      nomeFile: 'banca',
      sottoconti: [salvadanaio],
    );
    expect(doppio.movimenti.where((x) => x.valori['account_id'] == 'salvadanaio'), isEmpty);
  });
}
