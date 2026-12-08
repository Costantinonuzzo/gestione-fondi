import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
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
    // la palestra non si paga da agosto
    expect(c.fermi.map((f) => (f.voce.id, f.giorni)), [('p1', 129)]);
    expect(c.segnalazioni, 5);
  });
}
