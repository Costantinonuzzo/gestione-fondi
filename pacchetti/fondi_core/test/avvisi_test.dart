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
}
