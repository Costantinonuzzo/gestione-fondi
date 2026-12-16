import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

MeseConsigli mese(int m,
        {int entrate = 200000, int uscite = 150000, int essenziali = 0, Map<String, int>? cat}) =>
    MeseConsigli(
      mese: DateTime(2026, m),
      entrateCent: entrate,
      usciteCent: uscite,
      essenzialiCent: essenziali,
      perCategoria: cat ?? const {},
    );

Consiglio? primo(List<Consiglio> c, String tipo) => c.where((x) => x.tipo == tipo).firstOrNull;

void main() {
  final oggi = DateTime(2026, 12, 8);

  test('senza movimenti nessun consiglio; i mesi vuoti iniziali non contano', () {
    expect(generaConsigli(DatiConsigli(oggi: oggi, mesi: [mese(10, entrate: 0, uscite: 0)])), isEmpty);
    final c = generaConsigli(
      DatiConsigli(
        oggi: oggi,
        mesi: [mese(9, entrate: 0, uscite: 0), mese(10, entrate: 0, uscite: 0), mese(11, essenziali: 100000)],
        saldoCorrentiCent: 50000,
      ),
    );
    // media su un solo mese (novembre), non su tre
    expect(primo(c, 'fondo_emergenza')!.dato, contains('1.000,00 € al mese nell\'ultimo mese'));
  });

  test('fondo emergenza: scoperto, a posto, liquidità ferma', () {
    final mesi = [for (var m = 6; m <= 11; m++) mese(m, essenziali: 100000)];
    var c = generaConsigli(
        DatiConsigli(oggi: oggi, mesi: mesi, saldoCorrentiCent: 150000, saldoRisparmiCent: 50000));
    final f = primo(c, 'fondo_emergenza')!;
    expect(f.tono, TonoConsiglio.attenzione);
    expect(f.titolo, 'Fondo emergenza: copre 2 mesi');
    expect(f.testo, contains('almeno 3.000 €: ne mancano 1.000 €'));
    expect(f.azione, AzioneConsiglio.creaFondoEmergenze);
    expect(f.importoCent, 300000);
    expect(f.dato, contains('spese essenziali medie 1.000,00 € al mese negli ultimi 6 mesi'));

    c = generaConsigli(DatiConsigli(oggi: oggi, mesi: mesi, saldoCorrentiCent: 450000));
    expect(primo(c, 'fondo_emergenza')!.tono, TonoConsiglio.positivo);
    expect(primo(c, 'fondo_emergenza')!.titolo, 'Fondo emergenza a posto: 4,5 mesi');
    expect(primo(c, 'liquidita_ferma'), isNull);

    // 6 mesi di essenziali (6.000) + un mese di uscite (1.500) = 7.500: fermi 4.500
    c = generaConsigli(DatiConsigli(oggi: oggi, mesi: mesi, saldoCorrentiCent: 1200000));
    expect(primo(c, 'fondo_emergenza'), isNull);
    expect(primo(c, 'liquidita_ferma')!.titolo, 'Circa 4.500 € fermi oltre il fondo emergenza');

    // senza categorie essenziali si usa la spesa totale
    c = generaConsigli(DatiConsigli(oggi: oggi, mesi: [mese(11)], saldoCorrentiCent: 150000));
    expect(primo(c, 'fondo_emergenza')!.dato, contains('spese medie 1.500,00 €'));
  });

  test('tasso di risparmio: negativo, in calo, in crescita', () {
    final prima = [for (var m = 5; m <= 10; m++) mese(m)]; // 25% ogni mese
    var c = generaConsigli(DatiConsigli(oggi: oggi, mesi: [...prima, mese(11, uscite: 210000)]));
    expect(primo(c, 'tasso_risparmio')!.titolo, 'A novembre 2026 è uscito più di quanto è entrato');
    expect(primo(c, 'tasso_risparmio')!.testo, contains('100,00 €'));

    c = generaConsigli(DatiConsigli(oggi: oggi, mesi: [...prima, mese(11, uscite: 180000)]));
    final calo = primo(c, 'tasso_risparmio')!;
    expect(calo.titolo, 'Risparmio in calo a novembre 2026: 10%');
    expect(calo.dato, contains('media dei 6 mesi prima: 25%'));
    expect(calo.tono, TonoConsiglio.attenzione);

    // da 50% a 40%: in calo, ma ancora buono
    final ricchi = [for (var m = 5; m <= 10; m++) mese(m, uscite: 100000)];
    c = generaConsigli(DatiConsigli(oggi: oggi, mesi: [...ricchi, mese(11, uscite: 120000)]));
    expect(primo(c, 'tasso_risparmio')!.tono, TonoConsiglio.suggerimento);

    c = generaConsigli(DatiConsigli(oggi: oggi, mesi: [...prima, mese(11, uscite: 100000)]));
    expect(primo(c, 'tasso_risparmio')!.tono, TonoConsiglio.positivo);
    expect(primo(c, 'tasso_risparmio')!.titolo, 'Risparmio in crescita a novembre 2026: 50%');

    // con un solo mese prima: "del mese prima", non "dei 1 mesi prima"
    c = generaConsigli(DatiConsigli(oggi: oggi, mesi: [mese(10), mese(11, uscite: 100000)]));
    final uno = primo(c, 'tasso_risparmio')!;
    expect(uno.testo, 'Meglio del mese prima (25%).');
    expect(uno.dato, contains('media del mese prima: 25%'));
    expect(uno.dato, isNot(contains('dei 1')));
  });

  test('categorie in crescita: +30% e almeno 30 € sulla media dei 3 mesi prima', () {
    final c = generaConsigli(
      DatiConsigli(
        oggi: oggi,
        nomiCategorie: {'rist': 'Ristoranti', 'spesa': 'Spesa alimentare', 'bar': 'Bar'},
        mesi: [
          mese(8, cat: {'rist': 10000, 'spesa': 40000, 'bar': 1000}),
          mese(9, cat: {'rist': 10000, 'spesa': 40000, 'bar': 1000}),
          mese(10, cat: {'rist': 10000, 'spesa': 40000, 'bar': 1000}),
          // ristoranti +150%, spesa +10% (no), bar +200% ma solo 20 € (no)
          mese(11, cat: {'rist': 25000, 'spesa': 44000, 'bar': 3000}),
        ],
      ),
    );
    final crescita = c.where((x) => x.tipo == 'categoria_in_crescita').toList();
    expect(crescita, hasLength(1));
    expect(crescita.single.titolo, 'Ristoranti: +150% a novembre 2026');
    expect(crescita.single.testo, 'Hai speso 250,00 €, cioè 150,00 € in più della media dei 3 mesi prima.');
    expect(crescita.single.dato, 'Media agosto, settembre, ottobre: 100,00 € al mese');
    expect(crescita.single.categoryId, 'rist');
  });

  test('abbonamenti doppi, costo annuo e rincari', () {
    final c = generaConsigli(
      DatiConsigli(
        oggi: oggi,
        mesi: const [],
        ricorrenze: [
          RicorrenzaConsigli(
            id: 'a',
            nome: 'Spotify',
            tipo: 'abbonamento',
            importoCent: -1199,
            frequenza: Frequenza.mensile,
            categoryId: 'musica',
            nomeCategoria: 'Musica',
            pagamenti: [(DateTime(2026, 10, 3), 1099), (DateTime(2026, 11, 3), 1199)],
          ),
          const RicorrenzaConsigli(
            id: 'b',
            nome: 'Apple Music',
            tipo: 'abbonamento',
            importoCent: -1099,
            frequenza: Frequenza.mensile,
            categoryId: 'musica',
            nomeCategoria: 'Musica',
          ),
          RicorrenzaConsigli(
            id: 'c',
            nome: 'Luce',
            tipo: 'bolletta',
            importoCent: -6000,
            frequenza: Frequenza.bimestrale,
            pagamenti: [
              (DateTime(2026, 5, 20), 6000),
              (DateTime(2026, 7, 20), 5000),
              (DateTime(2026, 9, 20), 7000),
              (DateTime(2026, 11, 20), 9000),
            ],
          ),
        ],
      ),
    );
    final doppi = primo(c, 'abbonamenti_doppi')!;
    expect(doppi.titolo, '2 abbonamenti di Musica');
    expect(doppi.testo, 'Spotify e Apple Music costano insieme 22,98 € al mese. Ti servono tutti?');
    expect(doppi.chiave, 'abbonamenti_doppi:a+b');
    expect(primo(c, 'abbonamenti_totale')!.titolo, 'Abbonamenti: 275,76 € all\'anno');

    final rincaro = primo(c, 'rincaro')!;
    expect(rincaro.titolo, 'Spotify è aumentato: da 10,99 € a 11,99 €');
    expect(rincaro.testo, startsWith('Sono 12,00 € in più all\'anno.'));
    expect(rincaro.chiave, 'rincaro:a:2026-11-03');

    final bolletta = primo(c, 'bolletta_alta')!;
    expect(bolletta.titolo, 'Luce: ultima bolletta più alta (+50%)');
    expect(bolletta.dato, 'Ultimi pagamenti: 60,00 € · 50,00 € · 70,00 € · 90,00 €');
  });

  test('spese detraibili: promemoria più importante nella stagione del 730', () {
    DatiConsigli dati(DateTime oggi) => DatiConsigli(
          oggi: oggi,
          mesi: const [],
          annoDetraibili: 2026,
          detraibili: const {'Spese veterinarie': 12000, 'Spese sanitarie': 34000},
        );
    final dicembre = primo(generaConsigli(dati(oggi)), 'spese_730')!;
    expect(dicembre.titolo, 'Spese detraibili 2026: 460,00 €');
    expect(dicembre.dato, 'Spese sanitarie 340,00 € · Spese veterinarie 120,00 €');
    expect(dicembre.priorita, 22);
    final maggio = primo(generaConsigli(dati(DateTime(2027, 5, 10))), 'spese_730')!;
    expect(maggio.priorita, greaterThan(50));
    expect(maggio.testo, startsWith('È il periodo del 730'));
  });

  test('ordine: prima i consigli più importanti', () {
    final c = generaConsigli(
      DatiConsigli(
        oggi: oggi,
        mesi: [for (var m = 6; m <= 11; m++) mese(m, essenziali: 100000, uscite: m == 11 ? 250000 : 150000)],
        saldoCorrentiCent: 50000,
      ),
    );
    expect(c.map((x) => x.tipo).take(2), ['fondo_emergenza', 'tasso_risparmio']);
    for (var i = 1; i < c.length; i++) {
      expect(c[i - 1].priorita, greaterThanOrEqualTo(c[i].priorita));
    }
  });

  test('categoria in crescita su una base quasi nulla: i due importi, non la percentuale', () {
    final c = generaConsigli(
      DatiConsigli(
        oggi: oggi,
        nomiCategorie: {'abb': 'Abbigliamento'},
        mesi: [
          for (final m in [8, 9, 10]) mese(m, cat: {'abb': 1000}),
          mese(11, cat: {'abb': 32000}),
        ],
      ),
    );
    final crescita = c.where((x) => x.tipo == 'categoria_in_crescita').single;
    expect(crescita.titolo, 'Abbigliamento: da 10,00 € a 320,00 € a novembre 2026');
    expect(crescita.titolo, isNot(contains('%')));
  });
}
