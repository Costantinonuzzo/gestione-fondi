import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  DateTime d(int a, int m, int g) => DateTime(a, m, g);

  group('frequenze', () {
    test('RRULE andata e ritorno', () {
      for (final (f, testo) in [
        (Frequenza.mensile, 'FREQ=MONTHLY'),
        (
          const Frequenza(UnitaFrequenza.mese, intervallo: 2, giorno: 5),
          'FREQ=MONTHLY;INTERVAL=2;BYMONTHDAY=5'
        ),
        (const Frequenza(UnitaFrequenza.anno, giorno: 31, mese: 1), 'FREQ=YEARLY;BYMONTH=1;BYMONTHDAY=31'),
        (Frequenza.settimanale, 'FREQ=WEEKLY'),
        (const Frequenza(UnitaFrequenza.mese, giorno: -1), 'FREQ=MONTHLY;BYMONTHDAY=-1'),
      ]) {
        expect(f.toRrule(), testo);
        expect(Frequenza.daRrule(testo), f);
      }
      expect(Frequenza.daRrule('RRULE:freq=monthly;interval=3'), Frequenza.trimestrale);
      expect(() => Frequenza.daRrule('FREQ=DAILY'), throwsFormatException);
    });

    test('descrizione in italiano', () {
      expect(descriviFrequenza(const Frequenza(UnitaFrequenza.mese, giorno: 5), d(2026, 1, 1)),
          'Ogni mese, il giorno 5');
      expect(descriviFrequenza(Frequenza.bimestrale, d(2026, 1, 20)), 'Ogni 2 mesi, il giorno 20');
      expect(descriviFrequenza(Frequenza.annuale, d(2026, 3, 15)), 'Ogni anno, il 15 marzo');
      expect(descriviFrequenza(const Frequenza(UnitaFrequenza.mese, giorno: -1), d(2026, 1, 1)),
          'Ogni mese, l\'ultimo giorno');
    });

    test('date: fine mese, anni bisestili, intervalli', () {
      expect(occorrenze(Frequenza.mensile, d(2026, 1, 31), dal: d(2026, 1, 1), al: d(2026, 5, 1)).toList(),
          [d(2026, 1, 31), d(2026, 2, 28), d(2026, 3, 31), d(2026, 4, 30)]);
      expect(occorrenze(Frequenza.annuale, d(2024, 2, 29), dal: d(2024, 1, 1), al: d(2028, 12, 31)).toList(),
          [d(2024, 2, 29), d(2025, 2, 28), d(2026, 2, 28), d(2027, 2, 28), d(2028, 2, 29)]);
      expect(
          occorrenze(Frequenza.bimestrale, d(2026, 1, 10), dal: d(2026, 3, 1), al: d(2026, 12, 31)).toList(),
          [d(2026, 3, 10), d(2026, 5, 10), d(2026, 7, 10), d(2026, 9, 10), d(2026, 11, 10)]);
      expect(
          occorrenze(Frequenza.settimanale, d(2026, 12, 1), dal: d(2026, 12, 1), al: d(2026, 12, 20)).length,
          3);
      expect(
          occorrenze(Frequenza.mensile, d(2026, 1, 5),
                  dal: d(2026, 1, 1), al: d(2026, 12, 31), fine: d(2026, 3, 5))
              .length,
          3);
      expect(prossimaData(Frequenza.mensile, d(2026, 1, 5), d(2026, 12, 6)), d(2027, 1, 5));
      expect(prossimaData(Frequenza.mensile, d(2026, 1, 5), d(2026, 12, 6), fine: d(2026, 12, 31)), isNull);
    });

    test('costo mensile equivalente', () {
      expect(mensileEquivalenteCent(-1299, Frequenza.mensile), -1299);
      expect(mensileEquivalenteCent(-24000, Frequenza.annuale), -2000);
      expect(mensileEquivalenteCent(-9000, Frequenza.bimestrale), -4500);
      expect(mensileEquivalenteCent(-1000, Frequenza.settimanale), -4348);
    });
  });

  group('stato della scadenza', () {
    const mensile5 = Frequenza(UnitaFrequenza.mese, giorno: 5);

    test('pagata: la prossima e\' il mese dopo', () {
      final s = statoScadenza(
          frequenza: mensile5, inizio: d(2026, 8, 5), pagamenti: [d(2026, 12, 5)], oggi: d(2026, 12, 8));
      expect(s.stato, StatoPagamento.inRegola);
      expect(s.prossima, d(2027, 1, 5));
      expect(s.ultimoPagamento, d(2026, 12, 5));
    });

    test('non ancora trovata tra i movimenti', () {
      final s = statoScadenza(
          frequenza: mensile5, inizio: d(2026, 8, 5), pagamenti: [d(2026, 11, 4)], oggi: d(2026, 12, 8));
      expect(s.stato, StatoPagamento.daVerificare);
      expect(s.scadenzaAperta, d(2026, 12, 5));
      expect(s.prossima, d(2026, 12, 5));
    });

    test('pagamento con qualche giorno di scarto o in anticipo', () {
      expect(
          statoScadenza(
                  frequenza: mensile5,
                  inizio: d(2026, 8, 5),
                  pagamenti: [d(2026, 12, 7)],
                  oggi: d(2026, 12, 8))
              .stato,
          StatoPagamento.inRegola);
      final anticipo = statoScadenza(
          frequenza: mensile5,
          inizio: d(2026, 8, 5),
          pagamenti: [d(2026, 12, 5), d(2027, 1, 2)],
          oggi: d(2026, 12, 30));
      expect(anticipo.prossima, d(2027, 2, 5));
    });

    test('scadenza nuova senza storico: nessun allarme sul passato remoto', () {
      final s = statoScadenza(
          frequenza: Frequenza.annuale, inizio: d(2020, 3, 1), pagamenti: [], oggi: d(2026, 12, 8));
      expect(s.stato, StatoPagamento.inRegola);
      expect(s.prossima, d(2027, 3, 1));
    });
  });

  group('rilevamento', () {
    var n = 0;
    MovimentoStorico m(DateTime data, int cent, String descrizione,
            {String tipo = 'uscita', String conto = 'c1', String? categoria, String? ricorrenza}) =>
        MovimentoStorico(
            id: 'm${n++}',
            data: data,
            importoCent: cent,
            tipo: tipo,
            descrizione: descrizione,
            accountId: conto,
            spaceId: 's1',
            categoryId: categoria,
            recurrenceId: ricorrenza);

    final storico = [
      // abbonamento mensile a importo fisso
      for (final mese in [8, 9, 10, 11]) m(d(2026, mese, 12), -799, 'Google', categoria: 'cat-google'),
      // canone mensile, con un mese a 9 giorni di scarto
      m(d(2026, 8, 3), -999, 'Canone piano Metal'),
      m(d(2026, 9, 3), -999, 'Canone piano Metal'),
      m(d(2026, 10, 12), -999, 'Canone piano Metal'),
      m(d(2026, 11, 3), -999, 'Canone piano Metal'),
      // stipendio
      for (final mese in [8, 9, 10, 11])
        m(d(2026, mese, 27), 180000 + mese * 100, 'AZIENDA ESEMPIO SPA', tipo: 'entrata'),
      // bolletta bimestrale variabile
      m(d(2026, 7, 20), -8540, 'Enel Energia'),
      m(d(2026, 9, 19), -10210, 'Enel Energia'),
      m(d(2026, 11, 20), -9330, 'Enel Energia'),
      // spesa al supermercato: frequente ma importi diversi
      for (final g in [1, 8, 15, 22, 29]) m(d(2026, 11, g), -3000 - g * 250, 'Esselunga'),
      // bar: casuale
      m(d(2026, 11, 2), -150, 'Bar Centrale'),
      m(d(2026, 11, 3), -150, 'Bar Centrale'),
      m(d(2026, 11, 20), -150, 'Bar Centrale'),
      // abbonamento disdetto: ultimo pagamento a luglio
      for (final mese in [3, 4, 5, 6, 7]) m(d(2026, mese, 1), -1099, 'Spotify'),
      // giroconti al cointestato: non sono scadenze
      for (final mese in [8, 9, 10, 11]) m(d(2026, mese, 28), -150000, 'Cointestato', tipo: 'giroconto'),
      // gia' collegato a una scadenza
      for (final mese in [8, 9, 10, 11]) m(d(2026, mese, 1), -65000, 'Affitto', ricorrenza: 'r1'),
    ];

    test('qualche cambio di prezzo non rende l\'importo variabile, una bolletta si\'', () {
      final p = rilevaRicorrenze([
        // Netflix: 12,99 per sei mesi, poi 13,99 (rincaro)
        for (final mese in [1, 2, 3, 4, 5, 6]) m(d(2026, mese, 5), -1299, 'Netflix'),
        for (final mese in [7, 8, 9, 10, 11]) m(d(2026, mese, 5), -1399, 'Netflix'),
        // Spotify: sale, scende e risale, non e' un prezzo fisso
        m(d(2026, 7, 9), -1099, 'Spotify'),
        m(d(2026, 8, 9), -1199, 'Spotify'),
        m(d(2026, 9, 9), -1099, 'Spotify'),
        m(d(2026, 10, 9), -1199, 'Spotify'),
        m(d(2026, 11, 9), -1099, 'Spotify'),
      ], oggi: d(2026, 12, 8));
      final perNome = {for (final x in p) x.nome: x};
      expect(perNome['Netflix']!.importoVariabile, isFalse);
      expect(perNome['Netflix']!.importoCent, -1399);
      expect(perNome['Spotify']!.importoVariabile, isTrue);
      expect(ePrezzoAScalini([1299, 1299, 1399]), isTrue);
      expect(ePrezzoAScalini([1299, 1399, 1299]), isFalse);
      expect(ePrezzoAScalini([1299, 1399, 1499]), isFalse);
      expect(ePrezzoAScalini([1299]), isFalse);
      // due rincari di gennaio in due anni di pagamenti mensili: prezzo fisso
      expect(ePrezzoAScalini([...List.filled(12, 1299), ...List.filled(12, 1349), 1399]), isTrue);
      // una bolletta cambia quasi ogni volta
      expect(ePrezzoAScalini([6100, 5800, 6400, 6100, 7000, 6900]), isFalse);
    });

    test('trova abbonamenti, canoni, stipendio e bollette', () {
      final p = rilevaRicorrenze(storico, oggi: d(2026, 12, 8));
      final perNome = {for (final x in p) x.nome: x};
      expect(perNome.keys.toSet(), {'Google', 'Canone piano Metal', 'AZIENDA ESEMPIO SPA', 'Enel Energia'});

      final google = perNome['Google']!;
      expect(google.frequenza, const Frequenza(UnitaFrequenza.mese, giorno: 12));
      expect(google.importoCent, -799);
      expect(google.importoVariabile, isFalse);
      expect(google.prossima, d(2026, 12, 12));
      expect(google.movimenti, hasLength(4));
      expect(google.categoryId, 'cat-google');
      expect(google.testo, 'google');

      expect(perNome['Enel Energia']!.frequenza.intervallo, 2);
      expect(perNome['Enel Energia']!.importoVariabile, isTrue);
      expect(perNome['Enel Energia']!.prossima, d(2027, 1, 20));
      expect(perNome['AZIENDA ESEMPIO SPA']!.entrata, isTrue);
      expect(p.first.nome, 'AZIENDA ESEMPIO SPA'); // ordinate per importo
    });

    test('non ripropone quelle gia\' create', () {
      final p = rilevaRicorrenze(storico, oggi: d(2026, 12, 8), testiGiaCoperti: {'google', 'enel energia'});
      expect(p.map((x) => x.nome), isNot(contains('Google')));
      expect(p.map((x) => x.nome), isNot(contains('Enel Energia')));
    });

    test('riconosce i pagamenti di una scadenza', () {
      expect(
          eUnPagamento(
              testoScadenza: 'google',
              importoScadenzaCent: -799,
              descrizione: 'GOOGLE *YouTube',
              importoCent: -1199,
              tipo: 'uscita'),
          isTrue);
      expect(
          eUnPagamento(
              testoScadenza: 'google',
              importoScadenzaCent: -799,
              descrizione: 'Google',
              importoCent: 799,
              tipo: 'rimborso'),
          isFalse);
      expect(
          eUnPagamento(
              testoScadenza: 'affitto',
              importoScadenzaCent: -65000,
              descrizione: 'Mario',
              note: 'Affitto dicembre',
              importoCent: -65000,
              tipo: 'uscita'),
          isTrue);
    });
  });

  test('un bonifico a una persona non e\' una scadenza finche\' non si ripete quattro volte', () {
    var n = 0;
    MovimentoStorico m(DateTime data, String descrizione) => MovimentoStorico(
        id: 'p${n++}',
        data: data,
        importoCent: -5000,
        tipo: 'uscita',
        descrizione: descrizione,
        accountId: 'c1',
        spaceId: 's1');
    final tre = [
      for (final mese in [9, 10, 11]) m(DateTime(2026, mese, 5), 'Mario Rossi')
    ];
    expect(rilevaRicorrenze(tre, oggi: DateTime(2026, 12, 8)), isEmpty);
    final quattro = [
      for (final mese in [8, 9, 10, 11]) m(DateTime(2026, mese, 5), 'Mario Rossi')
    ];
    expect(rilevaRicorrenze(quattro, oggi: DateTime(2026, 12, 8)).map((p) => p.nome), ['Mario Rossi']);
    // un testo sconosciuto che non sembra una persona: bastano tre pagamenti
    final palestra = [
      for (final mese in [9, 10, 11]) m(DateTime(2026, mese, 5), 'FIT CLUB 24 ABBONAMENTO')
    ];
    expect(rilevaRicorrenze(palestra, oggi: DateTime(2026, 12, 8)), hasLength(1));

    expect(sembraNomeDiPersona('Mario Rossi'), isTrue);
    expect(sembraNomeDiPersona('MARIO ROSSI'), isTrue);
    expect(sembraNomeDiPersona('Anna Maria De Luca'), isTrue);
    expect(sembraNomeDiPersona('Rossi Srl'), isFalse);
    expect(sembraNomeDiPersona('Netflix'), isFalse);
    expect(sembraNomeDiPersona('Pagamento 123'), isFalse);
    expect(sembraNomeDiPersona('Bar Centrale'), isFalse);
  });
}
