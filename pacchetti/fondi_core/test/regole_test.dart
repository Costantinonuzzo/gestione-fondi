import 'dart:io';

import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  const abbonamenti = 'cat-abbonamenti';
  const bar = 'cat-bar';
  const stipendio = 'cat-stipendio';

  Regola regola(String id, String testo, String categoria,
          {VersoRegola verso = VersoRegola.spesa, String spazio = 'coppia', int priorita = 100}) =>
      Regola(
          id: id,
          spaceId: spazio,
          nome: testo,
          testi: [testo],
          verso: verso,
          categoryId: categoria,
          priorita: priorita);

  test('il testo viene normalizzato', () {
    expect(normalizzaTesto('  Caffè   BAR*Centrale  '), 'caffe bar centrale');
    expect(normalizzaTesto('MARIO ROSSI & ANNA BIANCHI'), 'mario rossi & anna bianchi');
  });

  test('corrispondenza per testo e verso', () {
    final r = regola('r1', 'Google', abbonamenti);
    expect(r.corrisponde(tipoMovimento: 'uscita', descrizione: 'GOOGLE *YouTube'), isTrue);
    expect(r.corrisponde(tipoMovimento: 'rimborso', descrizione: 'Google Play Apps'), isTrue);
    expect(r.corrisponde(tipoMovimento: 'entrata', descrizione: 'Google'), isFalse);
    expect(r.corrisponde(tipoMovimento: 'giroconto', descrizione: 'Google'), isFalse);
    expect(r.corrisponde(tipoMovimento: 'uscita', descrizione: 'Amazon', note: 'pagamento google'), isTrue);
    final e = regola('r2', 'azienda esempio', stipendio, verso: VersoRegola.entrata);
    expect(e.corrisponde(tipoMovimento: 'entrata', descrizione: 'AZIENDA ESEMPIO SPA'), isTrue);
    expect(e.corrisponde(tipoMovimento: 'uscita', descrizione: 'AZIENDA ESEMPIO SPA'), isFalse);
  });

  test('vince la regola dello stesso spazio, poi la priorita\', poi la piu\' specifica', () {
    final regole = [
      regola('generica', 'bar', bar),
      regola('specifica', 'bar centrale', abbonamenti),
      regola('altro spazio', 'bar centrale', stipendio, spazio: 'personale', priorita: 1),
    ];
    String? scelta(String spazio) =>
        scegliRegola(regole, spaceId: spazio, tipoMovimento: 'uscita', descrizione: 'Bar Centrale')?.id;
    expect(scelta('coppia'), 'specifica');
    expect(scelta('personale'), 'altro spazio');
    expect(
        scegliRegola(regole, spaceId: 'coppia', tipoMovimento: 'uscita', descrizione: 'Ristorante'), isNull);
  });

  test('andata e ritorno dalla riga del database', () {
    final r = Regola(
        id: 'r1',
        spaceId: 's1',
        nome: 'Google',
        testi: ['Google'],
        verso: VersoRegola.spesa,
        categoryId: abbonamenti,
        accountId: 'a1',
        priorita: 50);
    final letta = Regola.daRiga(r.comeRiga())!;
    expect(letta.testi, ['google']);
    expect(letta.categoryId, abbonamenti);
    expect(letta.accountId, 'a1');
    expect(letta.priorita, 50);
    expect(letta.attiva, isTrue);
    expect(Regola.daRiga({'id': 'x', 'space_id': 's', 'condizioni': '{}', 'azioni': '{}'}), isNull);
  });

  test('l\'import usa le regole, ma non per commissioni e giroconti', () {
    final csv = File('test/dati/revolut_it_esempio.csv').readAsStringSync();
    final esito = leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']);
    final piano = pianificaImport(
      esito: esito,
      destinazioni: {
        ProdottoRevolut.corrente: const DestinazioneConto(accountId: 'conto', spaceId: 'personale'),
      },
      hashEsistenti: {},
      utenteId: 'u',
      nomeFile: 'f.csv',
      regole: [
        regola('g', 'google', abbonamenti, spazio: 'personale'),
        regola('b', 'bar centrale', bar),
        regola('s', 'azienda esempio', stipendio, verso: VersoRegola.entrata),
        regola('canone', 'canone', bar), // non deve toccare la commissione
      ],
    );
    String? categoria(bool Function(Map<String, Object?>) dove) {
      final m = piano.movimenti.firstWhere((m) => dove(m.valori));
      return m.split.isEmpty ? null : m.split.single['category_id'] as String;
    }

    expect(categoria((v) => v['descrizione'] == 'Google' && (v['importo_cent'] as int) < 0), abbonamenti);
    expect(categoria((v) => v['importo_cent'] == 799), abbonamenti); // rimborso Google Play
    expect(categoria((v) => v['descrizione'] == 'Bar Centrale'), bar);
    expect(categoria((v) => v['importo_cent'] == 180000), stipendio);
    expect(categoria((v) => v['descrizione'] == 'Canone piano Metal'),
        idCategoria(CategoriePredefinite.canoneConto));
    expect(piano.categorizzatiDaRegole, 4);
  });
}
