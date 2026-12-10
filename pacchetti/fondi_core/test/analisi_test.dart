import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('mese a confronto con l\'anno scorso e con la media dei mesi con movimenti', () {
    final totali = {
      '2025-12': const TotaliAnalisi(200000, 150000),
      '2026-10': const TotaliAnalisi(200000, 120000),
      '2026-11': const TotaliAnalisi(220000, 140000),
      '2026-12': const TotaliAnalisi(210000, 160000),
    };
    final categorie = {
      '2025-12': {'casa': 80000, 'svago': 10000},
      '2026-10': {'casa': 80000, 'svago': 5000},
      '2026-11': {'casa': 80000, 'svago': 15000, 'viaggi': 20000},
      '2026-12': {'casa': 80000, 'svago': 30000},
    };
    final c = confrontaMese(DateTime(2026, 12, 15), totali: totali, categorie: categorie);
    // media sui mesi con movimenti tra dicembre 2025 e novembre 2026: 3 mesi
    expect(c.mesiMedia, 3);
    expect(c.uscite.attualeCent, 160000);
    expect(c.uscite.annoScorsoCent, 150000);
    expect(c.uscite.mediaCent, 136667);
    expect(percentuale(c.uscite.suAnnoScorso), '+7%');
    expect(percentuale(c.uscite.suMedia), '+17%');
    expect(c.risparmio.attualeCent, 50000);
    // categorie: prima quella cresciuta di piu' rispetto alla media
    expect(c.categorie.map((x) => x.id), ['svago', 'casa', 'viaggi']);
    expect(c.categorie.first.valore.mediaCent, 10000);
    expect(c.categorie.last.valore.attualeCent, 0);
    expect(c.categorie.last.valore.annoScorsoCent, 0);

    // primo mese d'uso: nessun confronto
    final primo = confrontaMese(DateTime(2025, 12), totali: totali, categorie: categorie);
    expect((primo.mesiMedia, primo.uscite.mediaCent, primo.uscite.annoScorsoCent), (0, null, null));
    expect(percentuale(primo.uscite.suMedia), '');
  });

  test('resoconto dell\'anno con l\'anno prima', () {
    final totali = {
      '2025-06': const TotaliAnalisi(100000, 90000),
      '2026-01': const TotaliAnalisi(200000, 150000),
      '2026-08': const TotaliAnalisi(200000, 260000),
    };
    final categorie = {
      '2025-06': {'casa': 60000},
      '2026-01': {'casa': 80000, 'svago': 20000},
      '2026-08': {'viaggi': 180000, 'casa': 80000},
    };
    final r = resocontoAnno(2026, totali: totali, categorie: categorie);
    expect(r.mesi, hasLength(12));
    expect(r.mesi[7].$2.usciteCent, 260000);
    expect((r.entrate.attualeCent, r.uscite.attualeCent, r.risparmio.attualeCent), (400000, 410000, -10000));
    expect(r.uscite.annoScorsoCent, 90000);
    expect(r.tassoRisparmio, closeTo(-0.025, 1e-9));
    expect(r.meseCaro, DateTime(2026, 8));
    expect(r.categorie.map((x) => (x.id, x.valore.attualeCent, x.valore.annoScorsoCent)), [
      ('viaggi', 180000, 0),
      ('casa', 160000, 60000),
      ('svago', 20000, 0),
    ]);
    // anno prima senza movimenti: niente confronto
    expect(resocontoAnno(2025, totali: totali, categorie: categorie).uscite.annoScorsoCent, isNull);
  });

  test(
      'mese in corso alla pari: anno scorso e media ai giorni passati, mese parziale fuori, % solo su basi vere',
      () {
    final totali = {
      '2025-12': const TotaliAnalisi(200000, 150000),
      '2026-09': const TotaliAnalisi(30000, 20000), // primo mese, cominciato a meta'
      '2026-10': const TotaliAnalisi(200000, 120000),
      '2026-11': const TotaliAnalisi(220000, 140000),
      '2026-12': const TotaliAnalisi(70000, 50000), // fino al 10 del mese
    };
    final categorie = {
      '2026-11': {'casa': 80000},
      '2026-12': {'casa': -5000}, // un rimborso: la spesa non e' negativa
    };
    final c = confrontaMese(DateTime(2026, 12, 10),
        totali: totali, categorie: categorie, giornoDiOggi: 10, esclusi: {'2026-09'});
    expect(c.parziale, isTrue);
    expect(c.frazione, closeTo(10 / 31, 0.0001));
    // media su dicembre 2025, ottobre e novembre (settembre escluso): 136.667 € x 10/31
    expect(c.mesiMedia, 3);
    expect(c.uscite.mediaCent, 44086);
    expect(c.uscite.annoScorsoCent, 48387);
    expect(c.uscite.attualeCent, 50000);
    expect(percentuale(c.uscite.suMedia), '+13%');
    expect(c.categorie.single.valore.attualeCent, 0);

    // fuori dal mese in corso niente riporto, e settembre conta se non lo si esclude
    final intero = confrontaMese(DateTime(2026, 12), totali: totali, categorie: categorie);
    expect((intero.parziale, intero.mesiMedia, intero.uscite.mediaCent), (false, 4, 107500));

    // sotto 5 € di riferimento la percentuale non dice niente
    expect(Confronto.variazione(100, 400), isNull);
    expect(Confronto.variazione(600, 500), closeTo(0.2, 0.0001));
    expect(percentuale(Confronto.variazione(31450, 100)), '');
  });
}
