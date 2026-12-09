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

  test('rimborsi attesi: motivo nella descrizione, separati dagli amici, avviso se in ritardo', () {
    expect(descrizioneRimborso(MotivoRimborso.reso, ' Scarpe '), 'Reso · Scarpe');
    expect(descrizioneRimborso(MotivoRimborso.notaSpese, ''), 'Nota spese');
    final reso = p('r', 'Amazon', 5990, descrizione: 'Reso · Scarpe', promemoria: DateTime(2026, 12, 19));
    expect(reso.motivo, MotivoRimborso.reso);
    expect(reso.dettaglio, 'Scarpe');
    expect(p('n', 'Azienda Esempio', 12000, descrizione: 'Nota spese').dettaglio, isNull);
    // una cena non e' un rimborso, e nemmeno un debito con lo stesso testo
    expect(p('c', 'Luca', 4000, descrizione: 'Resort al mare').rimborso, isFalse);
    expect(p('d', 'Luca', -4000, descrizione: 'Reso · Scarpe').rimborso, isFalse);

    final s = situazioneAmici([reso, p('1', 'Luca', 4000, descrizione: 'Cena')]);
    expect(s.persone.single.persona, 'Luca');
    expect(s.rimborsi.single.id, 'r');
    expect(s.rimborsiCent, 5990);
    expect(s.tiDevonoCent, 4000);

    final avvisi = avvisiAmici([reso], oggi: DateTime(2026, 12, 20));
    expect(avvisi.single.titolo, 'Il rimborso da Amazon non è ancora arrivato');
    expect(avvisi.single.testo, startsWith('Reso · Scarpe del 5/12'));
  });

  test('restituzioni riconosciute dal nome nella descrizione dell\'entrata', () {
    EntrataRecente e(String id, int giorno, int cent, String descrizione) =>
        EntrataRecente(id: id, data: DateTime(2026, 12, giorno), importoCent: cent, descrizione: descrizione);
    final prestiti = [
      p('luca', 'Luca Bianchi', 4000, descrizione: 'Cena'),
      p('amazon', 'Amazon', 5990, descrizione: 'Reso · Scarpe'),
      p('sara', 'Sara', 3000, data: DateTime(2026, 12, 10)),
      p('azienda', 'Azienda Esempio SpA', 12000, descrizione: 'Nota spese'),
    ];
    final r = trovaRestituzioni(prestiti, [
      e('t1', 6, 4000, 'Pagamento da LUCA BIANCHI'),
      e('t2', 7, 5990, 'AMAZON EU SARL rimborso'),
      e('t3', 7, 3000, 'Bonifico da SARA ROSSI'), // prima del prestito
      e('t4', 8, 99000, 'AZIENDA ESEMPIO SPA STIPENDIO'), // troppo grande
      e('t5', 9, 2000, 'Ricarica da Mario'), // nessun nome
      e('t6', 9, 12000, 'AZIENDA ESEMPIO SPA RIMBORSO SPESE'),
      e('t7', 9, 1000, 'Pagamento da LUCA BIANCHI'), // gia' preso il prestito di Luca
    ], escluse: {
      't6'
    });
    expect(r.map((x) => (x.prestito.id, x.entrata.id)), [('luca', 't1'), ('amazon', 't2')]);
    expect(r.first.importoCent, 4000);
    final avvisi = avvisiRestituzioni(r);
    expect(avvisi.first.chiave, 'restituzione:luca:t1');
    expect(avvisi.first.titolo, 'Luca Bianchi ti ha restituito i soldi?');
    expect(avvisi.last.titolo, 'È arrivato il rimborso da Amazon?');
    // senza escluse la nota spese viene riconosciuta (spa da sola non basta, esempio si')
    expect(
      trovaRestituzioni(prestiti, [e('t6', 9, 12000, 'AZIENDA ESEMPIO SPA RIMBORSO SPESE')])
          .single
          .prestito
          .id,
      'azienda',
    );
  });
}
