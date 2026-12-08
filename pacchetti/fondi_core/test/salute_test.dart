import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  MeseConsigli mese(int m, int entrate, int uscite, {int essenziali = 0}) => MeseConsigli(
        mese: DateTime(2026, m),
        entrateCent: entrate,
        usciteCent: uscite,
        essenzialiCent: essenziali,
      );

  RicorrenzaConsigli fissa(String nome, int cent, Frequenza f) =>
      RicorrenzaConsigli(id: nome, nome: nome, tipo: 'altro', importoCent: cent, frequenza: f);

  test('conti in ordine: punteggio alto e indicatori tutti buoni', () {
    final s = calcolaSalute(
      DatiConsigli(
        oggi: DateTime(2026, 12, 8),
        mesi: [
          mese(6, 0, 0),
          mese(7, 300000, 200000, essenziali: 100000),
          mese(8, 300000, 220000, essenziali: 100000),
          mese(9, 300000, 230000, essenziali: 100000),
          mese(10, 300000, 240000, essenziali: 100000),
          mese(11, 300000, 210000, essenziali: 100000),
        ],
        saldoCorrentiCent: 250000,
        saldoRisparmiCent: 400000,
        ricorrenze: [
          fissa('Affitto', -70000, Frequenza.mensile),
          fissa('Bollo', -24000, Frequenza.annuale),
          fissa('Stipendio', 300000, Frequenza.mensile),
        ],
      ),
    );
    expect(s.datiSufficienti, isTrue);
    expect(s.mesiAnalizzati, 3);
    expect(s.entrateMensiliCent, 300000);
    expect(s.usciteMensiliCent, 226666);
    final perChiave = {for (final i in s.indicatori) i.chiave: i};
    // (300000 - 226666) / 300000 = 24%
    expect(perChiave['risparmio']!.valore, '24%');
    expect(perChiave['risparmio']!.livello, LivelloSalute.buono);
    expect(s.fondo.mesiCoperti, 6.5);
    expect(perChiave['fondo']!.valore, '6,5 mesi');
    expect(perChiave['fondo']!.punti, 30);
    // 70000 + 2000 su 300000 = 24%
    expect(perChiave['fisse']!.valore, '24%');
    expect(perChiave['rosso']!.valore, '0 su 3');
    expect(perChiave['debiti']!.valore, 'Nessuno');
    expect(s.punteggio, 100);
    expect(s.livello, LivelloSalute.buono);
    expect(s.giudizio, 'In salute');
    expect(s.indicatori.fold<int>(0, (t, i) => t + i.massimo), 100);
  });

  test('mesi in rosso, poco fondo, spese fisse pesanti e debiti', () {
    final s = calcolaSalute(
      DatiConsigli(
        oggi: DateTime(2026, 12, 8),
        mesi: [
          mese(9, 200000, 230000),
          mese(10, 200000, 210000),
          mese(11, 200000, 180000),
        ],
        saldoCorrentiCent: -5000,
        saldoRisparmiCent: 100000,
        ricorrenze: [fissa('Affitto', -150000, Frequenza.mensile)],
      ),
      debitiCent: 900000,
    );
    final perChiave = {for (final i in s.indicatori) i.chiave: i};
    expect(perChiave['risparmio']!.livello, LivelloSalute.attenzione);
    expect(perChiave['risparmio']!.punti, 0);
    // senza categorie essenziali si usano tutte le spese: 100000 / 206666
    expect(s.fondo.soloEssenziali, isFalse);
    expect(s.fondo.liquidiCent, 100000);
    expect(perChiave['fondo']!.livello, LivelloSalute.attenzione);
    expect(perChiave['fondo']!.spiegazione, contains('Per 3 mesi mancano'));
    expect(perChiave['fisse']!.livello, LivelloSalute.attenzione);
    expect(perChiave['rosso']!.valore, '2 su 3');
    expect(perChiave['rosso']!.livello, LivelloSalute.attenzione);
    expect(perChiave['debiti']!.livello, LivelloSalute.attenzione);
    expect(s.livello, LivelloSalute.attenzione);
    expect(s.giudizio, 'Da migliorare');
  });

  test('senza dati: niente punteggio', () {
    final s = calcolaSalute(DatiConsigli(oggi: DateTime(2026, 12, 8), mesi: [mese(11, 0, 0)]));
    expect(s.datiSufficienti, isFalse);
    expect(s.fondo.mesiCoperti, 0);
    expect(s.fondo.mancantePer(3), 0);
  });
}
