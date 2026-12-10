import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  final dicembre = DateTime(2026, 12);
  final oggi = DateTime(2026, 12, 10);

  DatiPianoRisparmio dati({
    int entrate = 200000,
    int abituali = 200000,
    int necessita = 90000,
    int accantonamenti = 10000,
    int liquidi = 450000,
    List<ObiettivoPiano> obiettivi = const [],
    int messo = 0,
    int desideri = 0,
    int desideriMedi = 0,
  }) =>
      DatiPianoRisparmio(
        mese: dicembre,
        oggi: oggi,
        entrateMeseCent: entrate,
        entrateAbitualiCent: abituali,
        necessitaCent: necessita,
        accantonamentiCent: accantonamenti,
        liquidiCent: liquidi,
        obiettivi: obiettivi,
        messoDaParteCent: messo,
        desideriSpesiCent: desideri,
        desideriMediCent: desideriMedi,
      );

  test('mese normale: con l\'intensita\' piu\' forte si mette da parte di piu\'', () {
    final forte = calcolaPianoRisparmio(dati(messo: 20000, desideri: 10000));
    // margine 1.100 €: il 60% = 660 € (33% delle entrate)
    expect(forte.obiettivoCent, 66000);
    expect(forte.tasso, closeTo(0.33, 0.001));
    expect(forte.quote.map((q) => (q.tipo, q.importoCent)), [
      (TipoQuota.speseAnnuali, 10000),
      (TipoQuota.fondoCompleto, 56000), // verso i 6 mesi: 5.400 € contro 4.500 €
    ]);
    expect(forte.liberoPerDesideriCent, 44000);
    expect(forte.desideriRestantiCent, 34000);
    expect(forte.giorniRestanti, 22);
    expect(forte.desideriAlGiornoCent, 34000 ~/ 22);
    expect(forte.mancanteCent, 46000);
    expect(forte.avanzamento, closeTo(20000 / 66000, 0.0001));

    final equilibrato = calcolaPianoRisparmio(dati(), intensita: IntensitaRisparmio.equilibrato);
    expect(equilibrato.obiettivoCent, 44000);
    final leggero = calcolaPianoRisparmio(dati(), intensita: IntensitaRisparmio.leggero);
    expect(leggero.obiettivoCent, 27500);
    // leggero: fondo di 3 mesi gia' pieno, quindi il resto e' risparmio libero
    expect(leggero.quote.last.tipo, TipoQuota.libero);
  });

  test('mese con la tredicesima: quasi tutto l\'extra va da parte', () {
    final p = calcolaPianoRisparmio(dati(entrate: 370000));
    expect(p.extraCent, 170000);
    expect(p.obiettivoCent, 66000 + 153000);
    expect(p.consiglio, contains('in più del solito'));
    // variazioni piccole non sono extra
    expect(calcolaPianoRisparmio(dati(entrate: 220000)).extraCent, 0);
  });

  test('mese stretto: mai piu\' del margine, prima le spese annuali', () {
    final p = calcolaPianoRisparmio(dati(necessita: 195000));
    expect(p.obiettivoCent, 5000);
    expect(p.meseStretto, isTrue);
    expect(p.liberoPerDesideriCent, 0);
    expect(p.consiglio, contains('Mese stretto'));
  });

  test('obiettivi con data e fondo da costruire', () {
    final p = calcolaPianoRisparmio(
      dati(
        liquidi: 100000,
        obiettivi: [ObiettivoPiano(nome: 'Auto', alMeseCent: 80000, scadenza: DateTime(2027, 12))],
      ),
    );
    // per arrivare in tempo il piano sale fino all'80% del margine
    expect(p.obiettivoCent, 88000);
    final perTipo = {for (final q in p.quote) q.tipo: q};
    expect(perTipo[TipoQuota.speseAnnuali]!.importoCent, 10000);
    expect(perTipo[TipoQuota.fondoBase]!.importoCent, 39000); // meta' di quello che resta
    expect(perTipo[TipoQuota.obiettivo]!.importoCent, 39000);
    expect(p.obiettiviScoperti.single.nome, 'Auto');
    expect(p.quote.fold<int>(0, (t, q) => t + q.importoCent), p.obiettivoCent);
    expect(IntensitaRisparmio.daNome('equilibrato'), IntensitaRisparmio.equilibrato);
    expect(IntensitaRisparmio.daNome(null), IntensitaRisparmio.forte);
  });

  test('senza entrate: nessun piano', () {
    final p = calcolaPianoRisparmio(dati(entrate: 0, abituali: 0));
    expect(p.obiettivoCent, 0);
    expect(p.consiglio, contains('Servono le entrate'));
  });

  test('prima i risparmi: avviso all\'arrivo dello stipendio e promemoria se il piano resta indietro', () {
    final piano = calcolaPianoRisparmio(dati(messo: 10000));
    final subito =
        avvisiPianoRisparmio(piano, stipendio: DateTime(2026, 12, 8), oggi: DateTime(2026, 12, 10));
    expect(subito.single.chiave, 'risparmi:2026-12');
    expect(subito.single.tipo, TipoAvviso.primaIRisparmi);
    expect(subito.single.testo, contains('Sposta 560,00 €'));
    expect(subito.single.testo, contains('piano di dicembre'));

    // una settimana dopo, ancora meno di meta': promemoria
    final dopo = avvisiPianoRisparmio(piano, stipendio: DateTime(2026, 12, 1), oggi: DateTime(2026, 12, 10));
    expect(dopo.single.chiave, 'risparmi:2026-12:promemoria');
    // gia' a meta' o fatto: niente
    expect(
      avvisiPianoRisparmio(
        calcolaPianoRisparmio(dati(messo: 40000)),
        stipendio: DateTime(2026, 12, 1),
        oggi: DateTime(2026, 12, 10),
      ),
      isEmpty,
    );
    expect(
      avvisiPianoRisparmio(
        calcolaPianoRisparmio(dati(messo: 70000)),
        stipendio: DateTime(2026, 12, 8),
        oggi: DateTime(2026, 12, 10),
      ),
      isEmpty,
    );
    // stipendio non ancora arrivato, o del mese prima
    expect(avvisiPianoRisparmio(piano, oggi: DateTime(2026, 12, 10)), isEmpty);
    expect(avvisiPianoRisparmio(piano, stipendio: DateTime(2026, 11, 27), oggi: DateTime(2026, 12, 10)),
        isEmpty);
  });

  group('e se...', () {
    final auto = ObiettivoPiano(nome: 'Auto', alMeseCent: 30000, scadenza: DateTime(2027, 12));
    // un mese normale anche se a dicembre e' arrivata la tredicesima
    final oggi = dati(entrate: 300000, desideriMedi: 40000, obiettivi: [auto]);

    test('senza ipotesi non cambia nulla', () {
      final r = simulaSe(oggi, const IpotesiSe());
      expect(const IpotesiSe().vuota, isTrue);
      expect(r.pianoPrima.entrateCent, 200000);
      expect(r.pianoPrima.obiettivoCent, r.pianoDopo.obiettivoCent);
      expect(r.restanoAlMese.prima, 70000); // 2.000 - 900 - 400 di desideri
      expect(r.restanoAlMese.differenza, 0);
      expect(r.inUnAnno.prima, 720000); // (700 - 100 di spese annuali) x 12
      expect(r.mesiFondo.prima, 5);
      expect(r.obiettiviInTempo.prima, 1);
      expect(r.pianoInSalita, isFalse);
    });

    test('un affitto piu\' caro e una spesa grande: piano in salita e obiettivo a rischio', () {
      final r = simulaSe(oggi, const IpotesiSe(speseFisseCent: 50000, unaTantumCent: 200000));
      expect(r.restanoAlMese.dopo, 20000);
      expect(r.inUnAnno.dopo, -80000); // 100 x 12 - 2.000
      expect(r.mesiFondo.dopo, closeTo(1.79, 0.01));
      expect(r.pianoDopo.obiettivoCent, 60000);
      expect(r.obiettiviInTempo.dopo, 0);
      expect(r.pianoDopo.obiettiviScoperti.single.nome, 'Auto');
      expect(r.pianoInSalita, isTrue);
      expect(r.mancaPerIlPiano, 40000);
    });

    test('un aumento e meno desideri: resta di piu\' e il piano ci sta', () {
      final r = simulaSe(oggi, const IpotesiSe(entrateCent: 30000, taglioDesideri: 0.25),
          intensita: IntensitaRisparmio.equilibrato);
      expect(r.restanoAlMese.dopo, 110000); // 2.300 - 900 - 300
      expect(r.restanoAlMese.differenza, 40000);
      expect(r.pianoDopo.obiettivoCent, greaterThan(r.pianoPrima.obiettivoCent));
      expect(r.pianoInSalita, isFalse);
      expect(r.mancaPerIlPiano, 0);
    });
  });

  test('spese previste e obiettivi sopra l\'intensita\': le tre intensita\' coincidono, e si sa perche\'',
      () {
    final richieste = dati(
      accantonamenti: 80000,
      obiettivi: const [ObiettivoPiano(nome: 'Auto', alMeseCent: 50000)],
    );
    final leggero = calcolaPianoRisparmio(richieste, intensita: IntensitaRisparmio.leggero);
    final equilibrato = calcolaPianoRisparmio(richieste, intensita: IntensitaRisparmio.equilibrato);
    final forte = calcolaPianoRisparmio(richieste);
    // richiesti 1.300 € su 1.100 € di margine: si va all'80% del disponibile, per tutti
    expect([leggero.obiettivoCent, equilibrato.obiettivoCent, forte.obiettivoCent], [88000, 88000, 88000]);
    expect([leggero.obiettivoIntensitaCent, equilibrato.obiettivoIntensitaCent, forte.obiettivoIntensitaCent],
        [27500, 44000, 66000]);
    expect(leggero.guidatoDalleRichieste, isTrue);
    expect(forte.guidatoDalleRichieste, isTrue);
    // in un mese normale l'intensita' decide da sola
    expect(calcolaPianoRisparmio(dati()).guidatoDalleRichieste, isFalse);
  });
}
