import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final oggi = DateTime(2027, 3, 1);

  SpesaDaAccantonare spesa(
    String nome,
    int cent,
    Frequenza f,
    DateTime inizio, {
    DateTime? fine,
    DateTime? prossima,
    DateTime? creata,
  }) =>
      SpesaDaAccantonare(
        id: nome,
        nome: nome,
        importoCent: cent,
        frequenza: f,
        inizio: inizio,
        fine: fine,
        prossima: prossima,
        creata: creata,
      );

  test('una spesa annuale: quota di un dodicesimo e parte gia\' maturata', () {
    // bollo da 240 euro ogni 1 luglio: dal 1/7/2026 al 1/3/2027 sono passati 243 giorni su 365
    final a = calcolaAccantonamenti([
      spesa('Bollo', 24000, Frequenza.annuale, DateTime(2025, 7, 1)),
    ], oggi: oggi);
    expect(a.voci, hasLength(1));
    final v = a.voci.single;
    expect(v.prossima, DateTime(2027, 7, 1));
    expect(v.quotaMensileCent, 2000);
    expect(v.daAvereCent, (24000 * 243 / 365).round());
    expect(v.mesiMancanti, 4);
    expect(a.mensileCent, 2000);
    expect(a.mancanteCent(10000), v.daAvereCent - 10000);
    expect(a.mancanteCent(1000000), 0);
  });

  test('le spese mensili, le entrate e quelle finite non contano', () {
    final a = calcolaAccantonamenti([
      spesa('Affitto', 65000, Frequenza.mensile, DateTime(2026, 1, 5)),
      spesa('Luce', 9000, Frequenza.bimestrale, DateTime(2026, 1, 20)),
      spesa('Stipendio', -150000, Frequenza.mensile, DateTime(2026, 1, 27)),
      spesa('Vecchia', 30000, Frequenza.annuale, DateTime(2020, 1, 1), fine: DateTime(2026, 1, 1)),
    ], oggi: oggi);
    expect(a.vuoto, isTrue);
    expect(a.mensileCent, 0);
  });

  test('una spesa prevista una volta sola, inserita oggi: tutto diviso per i mesi che mancano', () {
    final vacanza = DateTime(2027, 8, 1);
    final a = calcolaAccantonamenti([
      spesa('Vacanza', 120000, Frequenza.annuale, vacanza, fine: vacanza, creata: oggi),
    ], oggi: oggi);
    final v = a.voci.single;
    expect(v.spesa.unaTantum, isTrue);
    expect(v.mesiMancanti, 5);
    expect(v.daAvereCent, 0);
    expect(v.quotaMensileCent, 24000);
  });

  test('una spesa una tantum inserita mesi fa: matura col tempo, la quota resta quella del piano', () {
    final regali = DateTime(2027, 12, 20);
    final a = calcolaAccantonamenti([
      spesa('Regali', 60000, Frequenza.annuale, regali, fine: regali, creata: DateTime(2026, 12, 20)),
    ], oggi: oggi);
    final v = a.voci.single;
    // 71 giorni su 365
    expect(v.daAvereCent, (60000 * 71 / 365).round());
    expect(v.quotaMensileCent, 5000);
  });

  test('le spese una tantum gia\' passate spariscono; ordine per data', () {
    final passata = DateTime(2027, 2, 1);
    final tagliando = DateTime(2027, 5, 10);
    final a = calcolaAccantonamenti([
      spesa('Passata', 10000, Frequenza.annuale, passata, fine: passata),
      spesa('Tagliando', 30000, Frequenza.annuale, tagliando, fine: tagliando),
      spesa('Assicurazione', 48000, Frequenza.semestrale, DateTime(2026, 4, 15)),
    ], oggi: oggi);
    expect([for (final v in a.voci) v.spesa.nome], ['Assicurazione', 'Tagliando']);
    expect(a.voci.first.prossima, DateTime(2027, 4, 15));
    expect(a.voci.first.quotaMensileCent, 8000);
    expect(a.voci.last.quotaMensileCent, 10000); // 3 mesi
  });

  test('una scadenza passata e non pagata: va coperta per intero', () {
    final a = calcolaAccantonamenti([
      spesa('TARI', 20000, Frequenza.annuale, DateTime(2025, 2, 20), prossima: DateTime(2027, 2, 20)),
    ], oggi: oggi);
    expect(a.voci.single.daAvereCent, 20000);
    expect(a.voci.single.quota, 1);
  });

  test('spesa una tantum: fuori dallo stato dopo due settimane, senza pagamento', () {
    final giorno = DateTime(2027, 2, 20);
    final s = statoScadenza(
      frequenza: Frequenza.annuale,
      inizio: giorno,
      fine: giorno,
      pagamenti: const [],
      oggi: DateTime(2027, 2, 25),
    );
    expect(s.stato, StatoPagamento.daVerificare);
    final dopo = statoScadenza(
      frequenza: Frequenza.annuale,
      inizio: giorno,
      fine: giorno,
      pagamenti: const [],
      oggi: DateTime(2027, 3, 10),
    );
    expect(dopo.stato, StatoPagamento.inRegola);
    expect(dopo.prossima, isNull);
    expect(eUnaTantum(giorno, giorno), isTrue);
    expect(eUnaTantum(giorno, null), isFalse);
    expect(eUnaTantum(giorno, DateTime(2028, 1, 1)), isFalse);
  });
}
