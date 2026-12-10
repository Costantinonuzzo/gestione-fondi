import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('senza risposte: 6 mesi generici, non su misura', () {
    final f = calcolaFondoSuMisura(const ProfiloFondo());
    expect(f.mesi, 6);
    expect(f.suMisura, isFalse);
    expect(f.importoCent(150000), 900000);
    expect(f.mancanteCent(speseMensiliCent: 150000, liquidiCent: 500000), 400000);
    expect(
        f.mesiPerArrivarci(speseMensiliCent: 150000, liquidiCent: 500000, risparmioMensileCent: 30000), 14);
    expect(
        f.mesiPerArrivarci(speseMensiliCent: 150000, liquidiCent: 500000, risparmioMensileCent: 0), isNull);
    expect(f.mesiPerArrivarci(speseMensiliCent: 150000, liquidiCent: 1000000, risparmioMensileCent: 0), 0);
  });

  test('lavoro stabile e due redditi: bastano 3 mesi', () {
    final f = calcolaFondoSuMisura(const ProfiloFondo(lavoroStabile: true, dueRedditi: true));
    expect(f.mesi, 3);
    expect(f.suMisura, isTrue);
    expect(f.motivi.single, contains('bastano 3 mesi'));
  });

  test('entrate non garantite, un reddito solo, persone a carico e spese fisse pesanti: 9 mesi (il massimo)',
      () {
    final f = calcolaFondoSuMisura(
      const ProfiloFondo(
          lavoroStabile: false, dueRedditi: false, personeACarico: true, speseFissePesanti: true),
    );
    expect(f.mesi, 9);
    expect(f.motivi, hasLength(4));
    expect(f.motivi.first, contains('+3 mesi'));
  });

  test('senza risposta sul lavoro, entrate molto variabili aggiungono un mese', () {
    expect(calcolaFondoSuMisura(const ProfiloFondo(dueRedditi: true, variabilitaEntrate: 0.4)).mesi, 4);
    expect(calcolaFondoSuMisura(const ProfiloFondo(dueRedditi: true, variabilitaEntrate: 0.1)).mesi, 3);
    // con la risposta, la variabilita' non conta due volte
    expect(calcolaFondoSuMisura(const ProfiloFondo(lavoroStabile: false, variabilitaEntrate: 0.4)).mesi, 6);
    expect(calcolaFondoSuMisura(const ProfiloFondo(lavoroStabile: true, variabilitaEntrate: 0.4)).mesi, 3);
  });

  test('variabilita\' delle entrate dai mesi', () {
    expect(variabilitaEntrate([200000, 200000, 200000]), 0);
    expect(variabilitaEntrate([200000, 200000]), isNull);
    expect(variabilitaEntrate([100000, 200000, 300000]), closeTo(0.5, 0.001));
    expect(variabilitaEntrate([0, 0, 0]), isNull);
  });

  test('il profilo si salva e si rilegge', () {
    const p =
        ProfiloFondo(lavoroStabile: true, dueRedditi: false, personeACarico: null, speseFissePesanti: true);
    final letto = ProfiloFondo.fromJson(p.toJson());
    expect(letto.lavoroStabile, isTrue);
    expect(letto.dueRedditi, isFalse);
    expect(letto.personeACarico, isNull);
    expect(letto.speseFissePesanti, isTrue);
    expect(letto.senzaRisposte, isFalse);
    expect(const ProfiloFondo(variabilitaEntrate: 0.3).senzaRisposte, isTrue);
    expect(p.copia(dueRedditi: true).dueRedditi, isTrue);
  });
}
