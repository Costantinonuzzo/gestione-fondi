import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('il tuo anno: mese migliore, spesa piu\' grande, negozi, giorni senza spese, categorie', () {
    final totali = {
      // 2025: solo dicembre
      '2025-12': const TotaliAnalisi(200000, 150000),
      '2026-10': const TotaliAnalisi(200000, 120000),
      '2026-11': const TotaliAnalisi(200000, 180000),
      '2026-12': const TotaliAnalisi(370000, 150000),
    };
    final categorie = {
      '2025-12': {'casa': 80000, 'svago': 30000},
      '2026-11': {'casa': 80000, 'svago': 10000, 'auto': 60000},
      '2026-12': {'casa': 80000, 'svago': 5000},
    };
    final r = resocontoAnno(2026, totali: totali, categorie: categorie);
    final spese = [
      for (final g in [1, 3, 5])
        SpesaAnno(data: DateTime(2026, 10, g), importoCent: 3000, descrizione: 'ESSELUNGA 123 MILANO'),
      SpesaAnno(data: DateTime(2026, 11, 2), importoCent: 60000, descrizione: 'OFFICINA ESEMPIO'),
      SpesaAnno(data: DateTime(2026, 11, 2), importoCent: 1500, descrizione: 'BAR CENTRALE'),
      SpesaAnno(data: DateTime(2025, 12, 2), importoCent: 99000, descrizione: 'anno prima'),
    ];
    final a = calcolaAnnoInBreve(
      DatiAnnoInBreve(
        resoconto: r,
        oggi: DateTime(2026, 12, 10),
        spese: spese,
        abbonamentiCent: 12000,
        patrimonioInizioCent: 500000,
        patrimonioFineCent: 790000,
        obiettiviRaggiunti: const ['Vacanza'],
      ),
    );
    expect(a.mesiConDati, 3);
    expect(a.meseMigliore, (DateTime(2026, 12), 220000));
    expect(a.spesaPiuGrande!.descrizione, 'OFFICINA ESEMPIO');
    expect(a.negozioPreferito!.nome, 'esselunga');
    expect(a.negozioPreferito!.volte, 3);
    expect(a.negozioPiuCaro!.nome, 'officina');
    // dal 1° ottobre al 10 dicembre: 71 giorni, 4 con spese
    expect(a.giorniContati, 71);
    expect(a.giorniSenzaSpese, 67);
    expect(a.categoriaSu, ('casa', 80000)); // 1.600 € contro 800 €
    expect(a.categoriaGiu, ('svago', -15000));
    expect(a.risparmioMensileCent, (80000 + 20000 + 220000) ~/ 3);
    expect(a.prossimoAnnoCent, a.risparmioMensileCent * 12);
    expect(a.variazionePatrimonioCent, 290000);

    // a inizio dicembre, prima dello stipendio, il mese ha solo spese: non abbassa il ritmo
    final inizio = calcolaAnnoInBreve(
      DatiAnnoInBreve(
        resoconto: resocontoAnno(
          2026,
          totali: {...totali, '2026-12': const TotaliAnalisi(0, 6000)},
          categorie: categorie,
        ),
        oggi: DateTime(2026, 12, 9),
        spese: const [],
      ),
    );
    expect(inizio.mesiConDati, 3);
    expect(inizio.risparmioMensileCent, (80000 + 20000) ~/ 2);
    expect(a.vuoto, isFalse);
  });

  test('anno da raccontare: dicembre l\'anno in corso, gennaio quello finito', () {
    expect(annoDaRaccontare(DateTime(2026, 12, 1)), 2026);
    expect(annoDaRaccontare(DateTime(2027, 1, 20)), 2026);
    expect(annoDaRaccontare(DateTime(2027, 2, 1)), isNull);
    final vuoto = calcolaAnnoInBreve(
      DatiAnnoInBreve(
          resoconto: resocontoAnno(2026, totali: const {}, categorie: const {}),
          oggi: DateTime(2026, 12, 10),
          spese: const []),
    );
    expect(vuoto.vuoto, isTrue);
    expect(vuoto.risparmioMensileCent, 0);
  });
}
