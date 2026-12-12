import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

Map<String, dynamic> tx({
  String? ref,
  String amount = '12.50',
  String indicatore = 'DBIT',
  String status = 'BOOK',
  String? creditor,
  String? debtor,
  List<String>? info,
  String data = '2026-12-05',
  String? codice,
  String? mcc,
}) =>
    {
      'entry_reference': ref,
      'transaction_amount': {'currency': 'EUR', 'amount': amount},
      'credit_debit_indicator': indicatore,
      'status': status,
      'booking_date': data,
      'value_date': data,
      'creditor': creditor == null ? null : {'name': creditor},
      'debtor': debtor == null ? null : {'name': debtor},
      'remittance_information': info,
      'bank_transaction_code': codice == null ? null : {'description': codice},
      'merchant_category_code': mcc,
    };

void main() {
  test('uscite, entrate, giroconti, salvadanaio, rimborsi e righe scartate', () {
    final esito = leggiMovimentiBanca([
      tx(ref: 'A1', creditor: 'Esselunga', info: ['ESSELUNGA MILANO'], mcc: '5411'),
      tx(
          ref: 'A2',
          amount: '1800.00',
          indicatore: 'CRDT',
          debtor: 'AZIENDA ESEMPIO SPA',
          info: ['Stipendio']),
      tx(ref: 'A3', amount: '500.00', creditor: 'MARIO ROSSI & ANNA BIANCHI', info: ['Spese casa']),
      tx(ref: 'A4', amount: '50.00', info: ['To pocket Vacanze']),
      tx(ref: 'A5', amount: '9.99', indicatore: 'CRDT', debtor: 'Amazon', info: ['Refund']),
      tx(ref: 'A6', status: 'PDNG', creditor: 'Bar'),
      tx(ref: 'A7', amount: '0.00', creditor: 'Prova'),
      tx(amount: '3.20', creditor: 'Bar Sport', data: '2026-12-06'),
      tx(amount: '3.20', creditor: 'Bar Sport', data: '2026-12-06'),
    ], contiPropri: [
      'Mario Rossi & Anna Bianchi'
    ]);

    expect(esito.righeLette, 9);
    expect(esito.scartate.map((s) => s.motivo), [MotivoScarto.nonCompletato, MotivoScarto.importoZero]);
    final m = esito.movimenti;
    expect(m, hasLength(7));
    expect(m[0].tipo, TipoMovimento.uscita);
    expect(m[0].importoCent, -1250);
    expect(m[0].controparte, 'Esselunga');
    expect(m[0].descrizione, 'ESSELUNGA MILANO');
    expect(m[0].importHash, 'eb:A1');
    expect(m[0].riga.tipoRevolut, 'CARD_PAYMENT');
    expect(m[0].riga.prodottoNormalizzato, ProdottoRevolut.corrente);
    expect(m[1].tipo, TipoMovimento.entrata);
    expect(m[1].importoCent, 180000);
    expect(m[1].controparte, 'AZIENDA ESEMPIO SPA');
    expect(m[2].tipo, TipoMovimento.giroconto);
    expect(m[2].contoProprioCollegato, 'Mario Rossi & Anna Bianchi');
    expect(m[3].tipo, TipoMovimento.giroconto);
    expect(m[3].versoSalvadanaio, isTrue);
    expect(m[4].tipo, TipoMovimento.rimborso);
    // senza riferimento: impronta stabile, e due movimenti uguali restano distinti
    expect(m[5].importHash, startsWith('eb:'));
    expect(m[5].importHash, isNot(m[6].importHash));
    final ancora = leggiMovimentiBanca([
      tx(amount: '3.20', creditor: 'Bar Sport', data: '2026-12-06'),
      tx(amount: '3.20', creditor: 'Bar Sport', data: '2026-12-06'),
    ]);
    expect(ancora.movimenti.map((x) => x.importHash), [m[5].importHash, m[6].importHash]);
  });

  test('importo con segno senza indicatore', () {
    final m = leggiMovimentiBanca([
      {
        'transaction_amount': {'currency': 'EUR', 'amount': '-7.00'},
        'booking_date': '2026-12-01',
        'remittance_information': ['Parcheggio'],
      },
    ]).movimenti.single;
    expect(m.importoCent, -700);
    expect(m.tipo, TipoMovimento.uscita);
  });

  test('il piano di import segna il formato psd2', () {
    final esito = leggiMovimentiBanca([
      tx(ref: 'B1', creditor: 'Netflix', info: ['Netflix'])
    ]);
    final piano = pianificaImport(
      esito: esito,
      destinazioni: {ProdottoRevolut.corrente: const DestinazioneConto(accountId: 'c', spaceId: 's')},
      hashEsistenti: {},
      utenteId: 'u',
      nomeFile: 'Revolut (collegamento)',
      formato: 'psd2',
    );
    expect(piano.batch.single['formato'], 'psd2');
    expect(piano.movimenti.single.valori['import_hash'], 'eb:B1');
    expect(piano.movimenti.single.valori['descrizione'], 'Netflix');
    final ripetuto = pianificaImport(
      esito: esito,
      destinazioni: {ProdottoRevolut.corrente: const DestinazioneConto(accountId: 'c', spaceId: 's')},
      hashEsistenti: {'eb:B1'},
      utenteId: 'u',
      nomeFile: 'x',
    );
    expect(ripetuto.movimenti, isEmpty);
    expect(ripetuto.giaPresenti, 1);
  });

  test('saldo e data di inizio della lettura', () {
    expect(
      saldoBanca([
        {
          'balance_type': 'CLAV',
          'balance_amount': {'amount': '100.00', 'currency': 'EUR'}
        },
        {
          'balance_type': 'CLBD',
          'balance_amount': {'amount': '1234.56', 'currency': 'EUR'}
        },
      ]),
      123456,
    );
    expect(saldoBanca([]), isNull);
    // Revolut da' solo il disponibile (ITAV), che ha gia' tolto le uscite in attesa:
    // il saldo da confrontare con i movimenti contabilizzati le rimette
    final disponibile = [
      {
        'balance_type': 'ITAV',
        'balance_amount': {'amount': '200.00', 'currency': 'EUR'}
      },
    ];
    final attesa = leggiInAttesa([
      {
        'status': 'PDNG',
        'transaction_amount': {'amount': '131.00', 'currency': 'EUR'},
        'credit_debit_indicator': 'DBIT',
        'transaction_date': '2026-12-11',
        'creditor': {'name': 'Amazon'},
      },
    ]);
    expect(attesa.single.importoCent, -13100);
    expect(saldoBancaLetto(disponibile)!.comprendeInAttesa, isTrue);
    expect(saldoContabileBanca(disponibile, attesa), 33100);
    expect(saldoContabileBanca(disponibile, const []), 20000);
    // un saldo contabile (CLBD) non comprende le attese: resta com'e'
    final contabile = [
      {
        'balance_type': 'CLBD',
        'balance_amount': {'amount': '200.00', 'currency': 'EUR'}
      },
    ];
    expect(saldoBancaLetto(contabile)!.comprendeInAttesa, isFalse);
    expect(saldoContabileBanca(contabile, attesa), 20000);
    expect(saldoContabileBanca([], attesa), isNull);
    // l'app conta anche le voci in attesa, come Revolut: deve avere il disponibile
    expect(saldoDisponibileBanca(disponibile, attesa), 20000);
    expect(saldoDisponibileBanca(contabile, attesa), 6900, reason: 'contabile meno le uscite in attesa');
    expect(saldoDisponibileBanca([], attesa), isNull);
    final oggi = DateTime(2026, 12, 8, 15);
    expect(dataInizioLettura(oggi: oggi), DateTime(2026, 9, 10));
    expect(dataInizioLettura(oggi: oggi, ultimoMovimento: DateTime(2026, 12, 5)), DateTime(2026, 12, 6));
    expect(dataInizioLettura(oggi: oggi, ultimoMovimento: DateTime(2026, 1, 5)), DateTime(2026, 9, 10));
    expect(dataInizioLettura(oggi: oggi, ultimoAggiornamento: DateTime(2026, 12, 7, 20)),
        DateTime(2026, 11, 27));
  });

  test('saldo di partenza di un conto vuoto collegato alla banca', () {
    final oggi = DateTime(2026, 12, 8, 15);
    final esito = leggiMovimentiBanca([
      tx(ref: 'a', amount: '20.00', data: '2026-12-03'),
      tx(ref: 'b', amount: '100.00', indicatore: 'CRDT', data: '2026-12-01'),
    ]);
    // 500 oggi, +100 e -20 letti: si partiva da 420 il primo dicembre
    final s = saldoPartenzaBanca(esito, 50000, oggi: oggi);
    expect(s.saldoCent, 42000);
    expect(s.data, DateTime(2026, 12, 1));
    final vuoto = saldoPartenzaBanca(leggiMovimentiBanca([]), 50000, oggi: oggi);
    expect((vuoto.saldoCent, vuoto.data), (50000, DateTime(2026, 12, 8)));
    // se la banca indica il saldo dopo ogni movimento, vale quello
    final conSaldo = leggiMovimentiBanca([
      {
        ...tx(ref: 'c', amount: '10.00', data: '2026-12-02'),
        'balance_after_transaction': {'amount': '990.00', 'currency': 'EUR'},
      },
    ]);
    expect(saldoPartenzaBanca(conSaldo, 50000, oggi: oggi).saldoCent, 100000);
  });
  test('abbina i movimenti della banca a quelli dell\'estratto', () {
    MovimentoDaAbbinare m(int giorno, int cent) => (data: DateTime(2026, 11, giorno), importoCent: cent);
    final vecchi = [m(22, -1850), m(22, -1850), m(3, 180000), m(10, -500)];
    final nuovi = [
      m(23, -1850), // pizzeria contabilizzata il giorno dopo
      m(23, -1850), // il secondo pagamento uguale
      m(3, 180000),
      m(20, -500), // stesso importo ma troppo lontano
      m(4, -999), // nessun corrispondente
    ];
    expect(abbinaMovimenti(vecchi, nuovi), {0: 0, 1: 1, 2: 2});
    // vince la data piu' vicina
    expect(abbinaMovimenti([m(1, -100), m(5, -100)], [m(4, -100)]), {0: 1});
    expect(abbinaMovimenti(const [], nuovi), isEmpty);
  });

  test('prelievo al bancomat: giroconto verso il conto Contanti dello stesso spazio', () {
    final esito = leggiMovimentiBanca([
      tx(ref: 'P1', amount: '50.00', info: ['Prelievo di contanti presso BANCOMAT Roma']),
      tx(ref: 'P2', amount: '20.00', info: ['Cash withdrawal at ATM']),
      tx(ref: 'P3', amount: '8.00', creditor: 'Bar Sport', info: ['Bar Sport'], mcc: '5812'),
    ]);
    expect(esito.movimenti.map((m) => m.riga.tipoRevolut), ['ATM', 'ATM', 'CARD_PAYMENT']);

    const conto = DestinazioneConto(accountId: 'personale', spaceId: 'spazio');
    var n = 0;
    PianoImport piano(Map<String, String> contanti) => pianificaImport(
          esito: esito,
          destinazioni: {ProdottoRevolut.corrente: conto},
          hashEsistenti: {},
          utenteId: 'u',
          nomeFile: 'banca',
          formato: 'psd2',
          nuovoId: () => 'id-${n++}',
          contantiPerSpazio: contanti,
        );

    // senza conto Contanti: restano uscite da categorizzare
    expect(piano(const {}).movimenti.map((m) => m.valori['tipo']), ['uscita', 'uscita', 'uscita']);

    final p = piano(const {'spazio': 'contanti', 'altro': 'contanti-altro'});
    expect(p.movimenti, hasLength(5));
    final prelievo = p.movimenti[0];
    final contanti = p.movimenti[1];
    expect(prelievo.valori['tipo'], 'giroconto');
    expect(prelievo.split, isEmpty);
    expect(contanti.valori['account_id'], 'contanti');
    expect(contanti.valori['tipo'], 'giroconto');
    expect(contanti.valori['importo_cent'], 5000);
    expect(contanti.valori['giroconto_id'], prelievo.valori['giroconto_id']);
    expect(contanti.valori['import_hash'], isNull);
    expect(contanti.valori['import_batch_id'], isNull);
    expect(p.movimenti[4].valori['tipo'], 'uscita', reason: 'il bar resta una spesa');
    expect(p.batch.single['importati'], 3);
  });

  test('movimenti in attesa: solo quelli PDNG, dal piu\' recente', () {
    final attesa = leggiInAttesa([
      tx(ref: 'B1', creditor: 'Esselunga'),
      tx(ref: 'B2', status: 'PDNG', creditor: 'Bar Sport', amount: '4.50', data: '2026-12-06'),
      tx(
          ref: 'B3',
          status: 'PDNG',
          indicatore: 'CRDT',
          debtor: 'Amazon',
          info: ['Rimborso ordine'],
          amount: '19.99',
          data: '2026-12-07'),
      tx(ref: 'B4', status: 'PDNG', amount: '0.00'),
    ]);
    expect(attesa, hasLength(2));
    expect(attesa[0].descrizione, 'Rimborso ordine');
    expect(attesa[0].importoCent, 1999);
    expect(attesa[0].data, DateTime(2026, 12, 7));
    expect(attesa[1].descrizione, 'Bar Sport');
    expect(attesa[1].importoCent, -450);
  });

  test('movimenti in attesa da salvare: impronta con il prefisso, data del pagamento', () {
    final t = tx(ref: 'C2', status: 'PDNG', creditor: 'Amazon', amount: '131.00', data: '2026-12-13')
      ..['transaction_date'] = '2026-12-11'
      ..['balance_after_transaction'] = {'amount': '69.00', 'currency': 'EUR'};
    final esito = leggiMovimentiInAttesa([
      tx(ref: 'C1', creditor: 'Esselunga'),
      t,
      tx(status: 'PDNG', creditor: 'Bar Sport', amount: '4.50', data: '2026-12-12'),
      tx(ref: 'C3', status: 'PDNG', amount: '0.00'),
    ]);
    expect(esito.righeLette, 3, reason: 'conta solo le voci in attesa');
    expect(esito.movimenti, hasLength(2));
    final amazon = esito.movimenti.first;
    expect(amazon.importHash, 'attesa:eb:C2');
    expect(eInAttesa(amazon.importHash), isTrue);
    expect(hashContabilizzato(amazon.importHash), 'eb:C2');
    expect(amazon.importoCent, -13100);
    expect(amazon.data, DateTime(2026, 12, 11), reason: 'il giorno del pagamento, non quello contabile');
    expect(amazon.riga.saldoCent, isNull, reason: 'il saldo dopo una voce in attesa non e\' affidabile');
    expect(amazon.riga.stato, 'PENDING');
    expect(esito.movimenti[1].importHash, startsWith('attesa:eb:'));
    // la lettura dei contabilizzati le scarta ancora
    expect(leggiMovimentiBanca([t]).movimenti, isEmpty);
    expect(eInAttesa('eb:C2'), isFalse);
    expect(eInAttesa(null), isFalse);
    expect(hashContabilizzato('eb:C2'), 'eb:C2');
  });

  test('voci in attesa diventate definitive: riferimento, importo, descrizione', () {
    MovimentoInAttesaDaAbbinare m(String hash, String data, int cent, String descrizione) =>
        (hash: hash, data: DateTime.parse(data), importoCent: cent, descrizione: descrizione);
    final attese = [
      m('attesa:eb:R1', '2026-12-10', -13100, 'Amazon'), // stesso riferimento
      m('attesa:eb:x1', '2026-12-10', -450, 'Bar Sport'), // stesso importo, riferimento diverso
      m('attesa:eb:x2', '2026-12-09', -2000, 'Hotel Roma'), // importo cambiato col cambio
      m('attesa:eb:x3', '2026-12-01', -999, 'Cinema'), // nessuno: pagamento non andato a buon fine
    ];
    final contabilizzati = [
      m('eb:N0', '2026-12-12', -2100, 'Hotel Roma'),
      m('eb:R1', '2026-12-12', -13050, 'Amazon'),
      m('eb:N1', '2026-12-11', -450, 'Bar'),
      m('eb:N2', '2026-12-12', -5000, 'Supermercato'),
      m('eb:N3', '2026-12-12', -999, 'Cinema'),
    ];
    expect(abbinaInAttesa(attese, contabilizzati), {0: 2, 1: 0, 2: 1});
    expect(abbinaInAttesa(const [], contabilizzati), isEmpty);
    // un importo troppo diverso non e' lo stesso pagamento
    expect(abbinaInAttesa([m('attesa:eb:y', '2026-12-10', -1000, 'Hotel Roma')], contabilizzati), isEmpty);
  });
}
