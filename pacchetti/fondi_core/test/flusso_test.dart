import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('flusso: entrate e spese con "Rimasto" e "Messo da parte"', () {
    final f = calcolaFlusso(
      entrate: {'Stipendio': 180000, 'Rimborsi': 5000, 'Zero': 0},
      spese: {'Casa': 70000, 'Alimentari': 40000, 'Trasporti': 10000},
      accantonatoCent: 20000,
    );
    expect(f.ingressi.map((n) => n.nome), ['Stipendio', 'Rimborsi']);
    expect(f.uscite.map((n) => n.nome), ['Casa', 'Alimentari', 'Trasporti', 'Messo da parte', 'Rimasto']);
    expect(f.uscite.last.cent, 185000 - 140000);
    expect(f.totaleCent, 185000);
    expect(f.uscite.fold(0, (t, n) => t + n.cent), f.totaleCent);
  });

  test('flusso: spese oltre le entrate vengono dai risparmi; le piccole in "Altre"', () {
    final f = calcolaFlusso(
      entrate: {'Stipendio': 100000},
      spese: {for (var i = 1; i <= 8; i++) 'C$i': i * 10000},
      massimo: 4,
    );
    expect(f.uscite.map((n) => n.nome), ['C8', 'C7', 'C6', 'Altre spese']);
    expect(f.uscite.last.cent, (1 + 2 + 3 + 4 + 5) * 10000);
    expect(f.ingressi.last.nome, 'Dai risparmi');
    expect(f.ingressi.last.tipo, TipoNodo.daiRisparmi);
    expect(f.ingressi.last.cent, 360000 - 100000);
    expect(calcolaFlusso(entrate: const {}, spese: const {}).vuoto, isTrue);
  });

  test('calendario: livelli per quartili, giorni senza spese, giorno piu\' caro', () {
    final c = calendarioSpese(DateTime(2026, 12, 15), {
      1: (65000, 1),
      2: (1000, 2),
      3: (2000, 1),
      4: (3000, 1),
      5: (4000, 1),
      6: (5000, 1),
      7: (6000, 1),
      8: (7000, 1),
      9: (-500, 1), // un rimborso
    });
    expect(c.giorni, hasLength(31));
    expect(c.vuotePrima, 1); // 1 dicembre 2026 e' martedi'
    expect(c.giorni[0].livello, 4);
    expect(c.giorni[1].livello, 1);
    expect(c.giorni[8].spesoCent, 0);
    expect(c.giorni[8].livello, 0);
    expect(c.totaleCent, 65000 + 28000);
    expect(c.giorniConSpese, 8);
    expect(c.giorniSenzaSpese(DateTime(2026, 12, 10)), 2); // 9 e 10
    expect(c.piuCaro?.giorno, DateTime(2026, 12, 1));
  });

  test('calendario con pochi giorni: livelli in proporzione al massimo', () {
    final c = calendarioSpese(DateTime(2026, 2), {1: (10000, 1), 2: (2000, 1)});
    expect(c.giorni, hasLength(28));
    expect(c.giorni[0].livello, 4);
    expect(c.giorni[1].livello, 1);
  });
}
