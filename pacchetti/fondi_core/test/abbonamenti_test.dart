import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  test('doppioni: la parola generica in testa al nome non basta a farne due uguali', () {
    VoceAbbonamento v(String id, String nome, {String? categoria}) => VoceAbbonamento(
          id: id,
          nome: nome,
          tipo: 'abbonamento',
          importoCent: -1000,
          frequenza: Frequenza.mensile,
          categoryId: categoria,
          nomeCategoria: categoria,
          pagamenti: [(DateTime(2026, 11, 20), 1000)],
        );
    final c = controllaAbbonamenti([
      v('a1', 'Abbonamento ATM', categoria: 'bus'),
      v('a2', 'Abbonamento Trenord', categoria: 'treno'),
      v('c1', 'Corso di yoga', categoria: 'sport'),
      v('c2', 'Corso di ceramica', categoria: 'hobby'),
      v('p1', 'Polizza casa Generali', categoria: 'casa'),
      v('p2', 'Polizza vita Allianz', categoria: 'vita'),
      v('n1', 'Netflix', categoria: 'video'),
      v('n2', 'Netflix Premium', categoria: 'video'),
      v('y1', 'Corso di yoga Wellhub', categoria: 'sport2'),
      // solo parole generiche: conta il nome intero
      v('k1', 'Canone conto', categoria: 'banca1'),
      v('k2', 'Canone carta', categoria: 'banca2'),
      v('k3', 'Canone conto', categoria: 'banca3'),
    ], oggi: DateTime(2026, 12, 8));
    expect(c.doppioni.map((d) => d.voci.map((x) => x.id).join(' ')),
        unorderedEquals(['n1 n2', 'c1 y1', 'k1 k3']));
  });

  test('controllo abbonamenti: totali, rincari, doppioni e quelli non piu\' pagati', () {
    final oggi = DateTime(2026, 12, 8);
    final voci = [
      VoceAbbonamento(
        id: 'n1',
        nome: 'Netflix',
        tipo: 'abbonamento',
        importoCent: -1399,
        frequenza: Frequenza.mensile,
        spazio: 'Personale',
        categoryId: 'video',
        nomeCategoria: 'Streaming video',
        pagamenti: [(DateTime(2026, 10, 5), 1299), (DateTime(2026, 11, 5), 1399)],
      ),
      VoceAbbonamento(
        id: 'n2',
        nome: 'Netflix Premium',
        tipo: 'abbonamento',
        importoCent: -1999,
        frequenza: Frequenza.mensile,
        spazio: 'Casa',
        categoryId: 'video',
        nomeCategoria: 'Streaming video',
        pagamenti: [(DateTime(2026, 12, 1), 1999)],
      ),
      VoceAbbonamento(
        id: 's1',
        nome: 'Spotify',
        tipo: 'abbonamento',
        importoCent: -1099,
        frequenza: Frequenza.mensile,
        categoryId: 'musica',
        nomeCategoria: 'Musica',
        pagamenti: [(DateTime(2026, 11, 20), 1099)],
      ),
      VoceAbbonamento(
        id: 'a1',
        nome: 'Apple Music',
        tipo: 'abbonamento',
        importoCent: -1099,
        frequenza: Frequenza.mensile,
        categoryId: 'musica',
        nomeCategoria: 'Musica',
        pagamenti: [(DateTime(2026, 11, 25), 1099)],
      ),
      VoceAbbonamento(
        id: 'p1',
        nome: 'Palestra',
        tipo: 'abbonamento',
        importoCent: -4000,
        frequenza: Frequenza.mensile,
        pagamenti: [(DateTime(2026, 8, 1), 4000)],
      ),
      VoceAbbonamento(
        id: 'r1',
        nome: 'RC auto',
        tipo: 'assicurazione',
        importoCent: -52000,
        frequenza: Frequenza.annuale,
        pagamenti: [(DateTime(2025, 3, 1), 48000), (DateTime(2026, 3, 1), 52000)],
      ),
      VoceAbbonamento(
        id: 'b1',
        nome: 'Luce',
        tipo: 'bolletta',
        importoCent: -9000,
        frequenza: Frequenza.bimestrale,
        pagamenti: [(DateTime(2026, 9, 1), 6000), (DateTime(2026, 11, 1), 9000)],
      ),
      VoceAbbonamento(
        id: 'st',
        nome: 'Stipendio',
        tipo: 'stipendio',
        importoCent: 180000,
        frequenza: Frequenza.mensile,
      ),
    ];
    final c = controllaAbbonamenti(voci, oggi: oggi);
    expect(c.abbonamenti.map((v) => v.id), ['p1', 'n2', 'n1', 's1', 'a1']);
    expect(c.abbonamentiMensiliCent, 4000 + 1999 + 1399 + 1099 + 1099);
    expect(c.fisse.take(2).map((v) => v.id), ['b1', 'r1'], reason: 'dalla piu\' cara all\'anno');
    expect(c.fisse.any((v) => v.id == 'st'), isFalse);
    // rincari: RC auto (+40 € l'anno) e Netflix (+1 € al mese = +12 €); la bolletta varia da sola
    expect(c.rincari.map((r) => r.voce.id), ['r1', 'n1']);
    expect(c.rincari.first.inPiuAllAnnoCent, 4000);
    expect(c.rincari.last.inPiuAllAnnoCent, 1200);
    // doppioni: Netflix due volte (stesso nome), Spotify e Apple Music (stessa categoria)
    expect(c.doppioni.map((d) => '${d.motivo}: ${d.voci.map((v) => v.id).join(' ')}'), [
      'stesso nome: n2 n1',
      'Musica: s1 a1',
    ]);
    // la bolletta della luce e' salita da 60 a 90: segnalata tra le bollette, non tra i rincari
    expect(c.bollette.map((r) => r.voce.id), ['b1']);
    expect(c.bollette.single.motivo, Rincaro.motivoPagamentoPrima);
    expect(c.daAggiornare, isEmpty);
    // la palestra non si paga da agosto
    expect(c.fermi.map((f) => (f.voce.id, f.giorni)), [('p1', 129)]);
    expect(c.segnalazioni, 6);
  });

  test('bollette contro l\'anno scorso, importi da aggiornare e rincari in un anno', () {
    final oggi = DateTime(2026, 12, 8);
    final voci = [
      // luce: lo stesso periodo dell'anno scorso costava 70, ora 95 (+36%)
      VoceAbbonamento(
        id: 'luce',
        nome: 'Luce',
        tipo: 'bolletta',
        importoCent: -7000,
        frequenza: Frequenza.bimestrale,
        importoStimato: true,
        pagamenti: [
          (DateTime(2025, 12, 3), 7000),
          (DateTime(2026, 2, 3), 8000),
          (DateTime(2026, 4, 3), 6000),
          (DateTime(2026, 6, 3), 5000),
          (DateTime(2026, 8, 3), 5000),
          (DateTime(2026, 10, 3), 6000),
          (DateTime(2026, 12, 3), 9500),
        ],
      ),
      // gas: senza un anno di storia si confronta con la media delle ultime tre (50 -> 90)
      VoceAbbonamento(
        id: 'gas',
        nome: 'Gas',
        tipo: 'bolletta',
        importoCent: -5000,
        frequenza: Frequenza.mensile,
        importoStimato: true,
        pagamenti: [
          (DateTime(2026, 9, 10), 5000),
          (DateTime(2026, 10, 10), 5000),
          (DateTime(2026, 11, 10), 5000),
          (DateTime(2026, 12, 7), 9000),
        ],
      ),
      // Spotify salvato a 9,99 ma pagato 12,99 da tre mesi: importo da aggiornare
      VoceAbbonamento(
        id: 'sp',
        nome: 'Spotify',
        tipo: 'abbonamento',
        importoCent: -999,
        frequenza: Frequenza.mensile,
        pagamenti: [
          (DateTime(2025, 11, 3), 999),
          (DateTime(2025, 12, 3), 1099),
          (DateTime(2026, 10, 3), 1299),
          (DateTime(2026, 11, 3), 1299),
          (DateTime(2026, 12, 3), 1299),
        ],
      ),
      // palestra: aumento appena arrivato e scadenza al prezzo vecchio
      VoceAbbonamento(
        id: 'pal',
        nome: 'Palestra',
        tipo: 'abbonamento',
        importoCent: -3000,
        frequenza: Frequenza.mensile,
        pagamenti: [(DateTime(2026, 11, 1), 3000), (DateTime(2026, 12, 1), 3500)],
      ),
    ];
    final c = controllaAbbonamenti(voci, oggi: oggi);
    // dalla differenza piu' grande: gas +40 €, luce +25 €
    expect(c.bollette.map((r) => r.voce.id), ['gas', 'luce']);
    final luce = c.bollette.last;
    expect(luce.motivo, Rincaro.motivoAnnoScorso);
    expect(luce.primaCent, 7000);
    expect(luce.dopoCent, 9500);
    expect(luce.aggiornabile, isFalse);
    final gas = c.bollette.first;
    expect(gas.motivo, Rincaro.motivoMedia);
    expect(gas.primaCent, 5000);

    expect(c.rincari.map((r) => r.voce.id), ['pal']);
    expect(c.rincari.single.aggiornabile, isTrue);
    // il rincaro appena segnalato non torna anche tra gli importi da aggiornare
    expect(c.daAggiornare.map((a) => a.voce.id), ['sp']);
    final sp = c.daAggiornare.single;
    expect(sp.nuovoCent, 1299);
    expect(sp.attualeCent, 999);
    expect(sp.differenzaCent, 300);
    expect(sp.dal, DateTime(2026, 11, 3));

    // in un anno: Spotify da 10,99 (dicembre 2025) a 12,99 = +24 € all'anno;
    // la palestra non ha un anno di storia e le bollette non contano
    expect(c.rincariAnnuali.map((r) => r.voce.id), ['sp']);
    expect(c.rincariAnnuali.single.primaCent, 1099);
    expect(c.rincariAnnuali.single.da, DateTime(2025, 12, 3));
    expect(c.rincariAnnuali.single.inPiuAllAnnoCent, 2400);
    expect(c.aumentoAnnuoCent, 2400);
    expect(c.baseAnnuaCent, 1099 * 12);
    expect(c.aumentoAnnuo, closeTo(2400 / 13188, 0.0001));
    expect(c.segnalazioni, 4);

    expect(confrontoBolletta([(DateTime(2026, 1, 1), 100)]), isNull);
  });
}
