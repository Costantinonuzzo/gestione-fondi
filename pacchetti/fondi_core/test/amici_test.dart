import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  Prestito p(String id, String persona, int cent,
          {int restituito = 0,
          DateTime? data,
          DateTime? promemoria,
          DateTime? saldato,
          String? descrizione}) =>
      Prestito(
        id: id,
        spaceId: 's',
        persona: persona,
        importoCent: cent,
        restituitoCent: restituito,
        data: data ?? DateTime(2026, 12, 5),
        promemoria: promemoria,
        saldatoIl: saldato,
        descrizione: descrizione,
      );

  test('chi deve quanto: per persona, restituzioni parziali, saldati esclusi', () {
    final s = situazioneAmici([
      p('1', 'Luca', 4000, descrizione: 'Cena'),
      p('2', 'luca ', 2000, restituito: 500, data: DateTime(2026, 12, 1)),
      p('3', 'Sara', -2500),
      p('4', 'Marta', 3000, saldato: DateTime(2026, 12, 6)),
      p('5', 'Paolo', 1000, restituito: 1000),
    ]);
    expect(s.persone.map((x) => x.persona), ['Luca', 'Sara']);
    expect(s.persone.first.restanteCent, 5500);
    expect(s.persone.first.prestiti.map((x) => x.id), ['2', '1']);
    expect(s.persone.last.restanteCent, -2500);
    expect(s.tiDevonoCent, 5500);
    expect(s.deviCent, 2500);
    expect(s.vuota, isFalse);
    expect(p('x', 'A', -3000, restituito: 1000).restanteCent, -2000);
  });

  test('promemoria: solo aperti con la data arrivata, chiave con la data', () {
    final oggi = DateTime(2026, 12, 20, 9);
    final avvisi = avvisiAmici([
      p('1', 'Luca', 4000, restituito: 1000, promemoria: DateTime(2026, 12, 20), descrizione: 'Cena'),
      p('2', 'Sara', -2500, promemoria: DateTime(2026, 12, 18)),
      p('3', 'Marta', 3000, promemoria: DateTime(2026, 12, 21)),
      p('4', 'Paolo', 1000, promemoria: DateTime(2026, 12, 1), saldato: DateTime(2026, 12, 2)),
      p('5', 'Anna', 1000),
    ], oggi: oggi);
    expect(avvisi.map((a) => a.chiave), ['amico:1:2026-12-20', 'amico:2:2026-12-18']);
    expect(avvisi.first.tipo, TipoAvviso.promemoriaAmico);
    expect(avvisi.first.titolo, 'Luca ti deve ancora ${formattaEuro(3000)}');
    expect(avvisi.first.testo, startsWith('Per Cena del 5/12.'));
    expect(avvisi.last.titolo, 'Devi ancora ${formattaEuro(2500)} a Sara');
  });
}
