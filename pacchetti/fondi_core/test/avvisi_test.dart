import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

MovimentoAvviso mov(
  String id,
  int cent, {
  String descrizione = 'Esselunga',
  String tipo = 'uscita',
  String conto = 'Revolut',
  String accountId = 'c1',
  DateTime? data,
  bool cointestato = false,
  bool daBanca = true,
  bool diAltri = false,
  String? chi,
  bool scadenza = false,
}) =>
    MovimentoAvviso(
      id: id,
      accountId: accountId,
      conto: conto,
      data: data ?? DateTime(2026, 12, 8),
      importoCent: cent,
      descrizione: descrizione,
      tipo: tipo,
      cointestato: cointestato,
      daBanca: daBanca,
      diAltri: diAltri,
      chi: chi,
      scadenza: scadenza,
    );

void main() {
  test('spese grandi, spese dell\'altra persona sul cointestato e riepilogo dei nuovi', () {
    final avvisi = avvisiMovimenti(
      nuovi: [
        mov('m1', -23000, descrizione: 'Mediaworld'),
        mov('m2', -6000, descrizione: 'Ristorante', cointestato: true, diAltri: true, chi: 'Anna'),
        mov('m3', -6000, descrizione: 'Pizzeria', cointestato: true),
        mov('m4', -50000, descrizione: 'Affitto', scadenza: true),
        mov('m5', 180000, descrizione: 'Stipendio', tipo: 'entrata'),
        mov('m6', -20000, descrizione: 'Verso Risparmi', tipo: 'giroconto'),
        mov('m7', -1200, descrizione: 'Bar', daBanca: false),
      ],
    );
    expect(avvisi.map((a) => a.tipo), [
      TipoAvviso.spesaGrande,
      TipoAvviso.spesaCointestato,
      TipoAvviso.nuoviMovimenti,
    ]);
    expect(avvisi[0].titolo, 'Spesa di 230,00 €');
    expect(avvisi[0].testo, 'Mediaworld · Revolut');
    expect(avvisi[0].chiave, 'grande:m1');
    expect(avvisi[1].titolo, 'Spesa sul conto cointestato: 60,00 €');
    expect(avvisi[1].testo, 'Ristorante · Anna · Revolut');
    // il riepilogo non ripete le spese gia' segnalate, i giroconti e quelli a mano
    expect(avvisi[2].titolo, '3 movimenti nuovi');
    expect(avvisi[2].testo, '-500,00 € Affitto · -60,00 € Pizzeria · 1.800,00 € Stipendio');

    // con l'app aperta niente riepilogo; con soglie a zero niente spese grandi
    expect(
      avvisiMovimenti(
        nuovi: [mov('m1', -23000)],
        soglie: const SoglieAvvisi(spesaGrandeCent: 0),
        riepilogoNuovi: false,
      ),
      isEmpty,
    );
  });

  test('addebiti doppi: stesso conto, importo e descrizione entro due giorni', () {
    final ieri = DateTime(2026, 12, 7);
    final avvisi = avvisiMovimenti(
      nuovi: [
        mov('n1', -4999, descrizione: 'AMAZON.IT*AB12'),
        mov('n2', -150, descrizione: 'Caffè'),
        mov('n3', -2500, descrizione: 'Benzina', accountId: 'c2'),
      ],
      recenti: [
        mov('v1', -4999, descrizione: 'amazon.it ab12', data: ieri),
        mov('v2', -150, descrizione: 'Caffè', data: ieri),
        mov('v3', -2500, descrizione: 'Benzina', accountId: 'c1', data: ieri),
        mov('v4', -4999, descrizione: 'AMAZON.IT*AB12', data: DateTime(2026, 12, 1)),
      ],
      riepilogoNuovi: false,
    );
    expect(avvisi, hasLength(1));
    expect(avvisi.single.tipo, TipoAvviso.addebitoDoppio);
    expect(avvisi.single.chiave, 'doppio:n1:v1');
    expect(avvisi.single.testo, 'AMAZON.IT*AB12: 49,99 € il 7/12 e il 8/12 · Revolut');

    // due nuovi uguali tra loro: un solo avviso
    final due = avvisiMovimenti(
      nuovi: [mov('a', -3000, descrizione: 'Netflix'), mov('b', -3000, descrizione: 'Netflix')],
      riepilogoNuovi: false,
    );
    expect(due.map((a) => a.chiave), ['doppio:a:b']);
  });

  test('budget all\'80% e superati, una volta per soglia e mese', () {
    final dicembre = DateTime(2026, 12);
    AndamentoBudget a(int limite, int speso) =>
        AndamentoBudget(limiteCent: limite, spesoCent: speso, mese: dicembre, oggi: DateTime(2026, 12, 20));
    final avvisi = avvisiBudget([
      BudgetAvviso(id: 'b1', nome: 'Alimentari › Spesa', andamento: a(40000, 33000)),
      BudgetAvviso(id: 'b2', nome: 'Ristoranti', andamento: a(10000, 12550), spazio: 'Casa'),
      BudgetAvviso(id: 'b3', nome: 'Svago', andamento: a(10000, 5000)),
      BudgetAvviso(id: 'b4', nome: 'Vuoto', andamento: a(0, 5000)),
    ], mese: dicembre);
    expect(avvisi.map((x) => x.chiave), ['budget:b1:2026-12:80', 'budget:b2:2026-12:100']);
    expect(avvisi[0].titolo, 'Budget al 82%: Alimentari › Spesa');
    expect(avvisi[0].testo, 'Restano 70,00 € su 400,00 € per questo mese');
    expect(avvisi[1].titolo, 'Budget superato: Ristoranti (Casa)');
    expect(avvisi[1].testo, 'Spesi 125,50 € su 100,00 €, 25,50 € oltre il limite');
  });

  _riepilogoSettimana();
}

void _riepilogoSettimana() {
  group('riepilogo della settimana', () {
    test('si manda la domenica sera e il lunedi\' mattina', () {
      expect(settimanaDaRiassumere(DateTime(2027, 3, 7, 17, 59)), isNull); // domenica
      expect(settimanaDaRiassumere(DateTime(2027, 3, 7, 18)), DateTime(2027, 3, 1));
      expect(settimanaDaRiassumere(DateTime(2027, 3, 8, 11, 30)), DateTime(2027, 3, 1));
      expect(settimanaDaRiassumere(DateTime(2027, 3, 8, 12)), isNull);
      expect(settimanaDaRiassumere(DateTime(2027, 3, 5, 20)), isNull); // venerdi'
    });

    test('testo con spese, confronto, categorie, budget e scadenze in arrivo', () {
      final a = avvisoRiepilogoSettimana(
        RiepilogoSettimana(
          lunedi: DateTime(2027, 3, 1),
          spesoCent: 31240,
          spesoPrimaCent: 35500,
          categorie: const [('Alimentari', 12000), ('Trasporti', 4500), ('Casa', 1000)],
          budgetSuperati: 1,
          budgetAttenzione: 2,
          prossime: [
            ('Affitto', DateTime(2027, 3, 8), 65000),
            ('Netflix', DateTime(2027, 3, 10), 1299),
            ('Palestra', DateTime(2027, 3, 11), 4000),
            ('Luce', DateTime(2027, 3, 12), 8000),
          ],
        ),
      )!;
      expect(a.tipo, TipoAvviso.riepilogoSettimana);
      expect(a.chiave, 'settimana:2027-03-01');
      expect(a.titolo, 'La tua settimana: ${formattaEuro(31240)} di spese');
      expect(a.testo, contains('Hai speso ${formattaEuro(31240)} (-12% sulla settimana prima).'));
      expect(
          a.testo, contains('Di più: Alimentari ${formattaEuro(12000)}, Trasporti ${formattaEuro(4500)}.'));
      expect(a.testo, isNot(contains('Casa')));
      expect(a.testo, contains('Budget: 1 superato, 2 quasi al limite.'));
      expect(a.testo, contains('Affitto ${formattaEuro(65000)} lunedì'));
      expect(a.testo, contains('e altre 1.'));
    });

    test('settimana senza nulla: nessun avviso', () {
      expect(
        avvisoRiepilogoSettimana(
            RiepilogoSettimana(lunedi: DateTime(2027, 3, 1), spesoCent: 0, spesoPrimaCent: 0)),
        isNull,
      );
      final solo = avvisoRiepilogoSettimana(
        RiepilogoSettimana(
          lunedi: DateTime(2027, 3, 1),
          spesoCent: 0,
          spesoPrimaCent: 1000,
          prossime: [('Bollo', DateTime(2027, 3, 9), 24000)],
        ),
      )!;
      expect(solo.titolo, 'La tua settimana');
      expect(solo.testo, startsWith('Nessuna spesa questa settimana.'));
    });
  });

  group('riepilogo del mese', () {
    test('arriva dal primo alle 9 fino al quinto giorno e riguarda il mese finito', () {
      expect(meseDaRiassumere(DateTime(2027, 4, 1, 8, 59)), isNull);
      expect(meseDaRiassumere(DateTime(2027, 4, 1, 9)), DateTime(2027, 3));
      expect(meseDaRiassumere(DateTime(2027, 4, 5, 23)), DateTime(2027, 3));
      expect(meseDaRiassumere(DateTime(2027, 4, 6)), isNull);
      expect(meseDaRiassumere(DateTime(2027, 4, 20)), isNull);
      expect(meseDaRiassumere(DateTime(2027, 1, 2)), DateTime(2026, 12));
    });

    test('entrate, spese col mese prima, messi da parte, interessi e categorie', () {
      final a = avvisoRiepilogoMese(
        RiepilogoMese(
          mese: DateTime(2027, 3),
          entrateCent: 200000,
          usciteCent: 132000,
          usciteMesePrimaCent: 120000,
          messiDaParteCent: 30000,
          interessiCent: 1234,
          categorie: [('Alimentari', 40000), ('Casa', 35000), ('Svago', 10000)],
        ),
      )!;
      expect(a.tipo, TipoAvviso.riepilogoMese);
      expect(a.chiave, 'mese:2027-03');
      expect(a.titolo, 'Il tuo marzo: ti sono rimasti ${formattaEuro(68000)}');
      expect(a.testo,
          contains('Entrate ${formattaEuro(200000)}, spese ${formattaEuro(132000)} (+10% su febbraio).'));
      expect(a.testo, contains('Messi da parte ${formattaEuro(30000)}.'));
      expect(a.testo, contains('Interessi del deposito ${formattaEuro(1234)}.'));
      expect(a.testo, contains('Di più: Alimentari ${formattaEuro(40000)}, Casa ${formattaEuro(35000)}.'));
      expect(a.testo, isNot(contains('Svago')));
    });

    test('speso piu\' delle entrate, gennaio confrontato con dicembre, mese vuoto', () {
      final a = avvisoRiepilogoMese(
        RiepilogoMese(
          mese: DateTime(2027, 1),
          entrateCent: 100000,
          usciteCent: 115000,
          usciteMesePrimaCent: 230000,
        ),
      )!;
      expect(a.chiave, 'mese:2027-01');
      expect(a.titolo, 'Il tuo gennaio: hai speso ${formattaEuro(15000)} più delle entrate');
      expect(a.testo, contains('(-50% su dicembre).'));
      expect(a.testo, isNot(contains('Messi da parte')));
      expect(a.testo, isNot(contains('Interessi')));
      final senzaPrima = avvisoRiepilogoMese(
        RiepilogoMese(mese: DateTime(2027, 5), entrateCent: 1000, usciteCent: 500),
      )!;
      expect(senzaPrima.testo, 'Entrate ${formattaEuro(1000)}, spese ${formattaEuro(500)}.');
      expect(
          avvisoRiepilogoMese(RiepilogoMese(mese: DateTime(2027, 5), entrateCent: 0, usciteCent: 0)), isNull);
    });
  });
}
