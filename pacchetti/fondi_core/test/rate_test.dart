import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

MovimentoStorico _m(String id, DateTime data, int importoCent, String descrizione, {String? recurrenceId}) =>
    MovimentoStorico(
      id: id,
      data: data,
      importoCent: importoCent,
      tipo: 'uscita',
      descrizione: descrizione,
      accountId: 'c1',
      spaceId: 's1',
      recurrenceId: recurrenceId,
    );

void main() {
  test('fornitore a rate: riconosciuto dal nome, PayPal solo se parla di rate', () {
    expect(fornitoreRate('Klarna*ZALANDO')?.nome, 'Klarna');
    expect(fornitoreRate('SCALAPAY S.R.L.')?.nome, 'Scalapay');
    expect(fornitoreRate('PayPal *Spotify'), isNull);
    expect(fornitoreRate('PayPal paga in 3 rate - Zalando')?.nome, 'PayPal');
    expect(fornitoreRate('Clearpay')?.rateAbituali, 4);
    expect(fornitoreRate('Hotel Palma'), isNull);
    expect(fornitoreRate('BAR ALMA'), isNull);
    expect(fornitoreRate('Alma - rata 2 di 3')?.nome, 'Alma');
    expect(fornitoreRate('Esselunga'), isNull);
  });

  test('acquisti a rate: due rate uguali a un mese di distanza, con l\'ultima recente', () {
    final oggi = DateTime(2026, 11, 20);
    final proposte = rilevaRate([
      // 2 rate Klarna da 49,90: ne manca una
      _m('k1', DateTime(2026, 10, 5), -4990, 'Klarna*ZALANDO'),
      _m('k2', DateTime(2026, 11, 4), -4990, 'Klarna*ZALANDO'),
      // 3 rate Scalapay: piano finito, niente da proporre
      _m('s1', DateTime(2026, 9, 2), -3000, 'Scalapay'),
      _m('s2', DateTime(2026, 10, 2), -3000, 'Scalapay'),
      _m('s3', DateTime(2026, 11, 2), -3000, 'Scalapay'),
      // due pagamenti Klarna a dieci giorni: acquisti diversi
      _m('k3', DateTime(2026, 11, 1), -1500, 'Klarna'),
      _m('k4', DateTime(2026, 11, 11), -1500, 'Klarna'),
      // due rate Klarna ma l'ultima tre mesi fa: piano abbandonato o concluso
      _m('k5', DateTime(2026, 7, 1), -2000, 'Klarna'),
      _m('k6', DateTime(2026, 8, 1), -2000, 'Klarna'),
      // PayPal mensile uguale: e' un abbonamento, non rate
      _m('p1', DateTime(2026, 10, 10), -999, 'PayPal *Spotify'),
      _m('p2', DateTime(2026, 11, 10), -999, 'PayPal *Spotify'),
      // gia' collegate a una scadenza
      _m('r1', DateTime(2026, 10, 15), -7000, 'Klarna', recurrenceId: 'x'),
      _m('r2', DateTime(2026, 11, 15), -7000, 'Klarna', recurrenceId: 'x'),
    ], oggi: oggi);
    expect(proposte, hasLength(1));
    final p = proposte.single;
    expect(p.fornitore.nome, 'Klarna');
    expect(p.rataCent, 4990);
    expect(p.pagate, 2);
    expect(p.totaleRate, 3);
    expect(p.rimanenti, 1);
    expect(p.residuoCent, 4990);
    expect(p.totaleCent, 14970);
    expect(p.inizio, DateTime(2026, 10, 5));
    expect(p.prossima, DateTime(2026, 12, 5));
    expect(p.fine, DateTime(2026, 12, 5));
    expect(p.movimenti, ['k1', 'k2']);
    // con 4 rate in tutto
    final q = p.conRate(4);
    expect(q.rimanenti, 2);
    expect(q.fine, DateTime(2027, 1, 5));
  });

  test('piano a rate salvato: rate passate contate come pagate, residuo e quadro', () {
    final mensile = frequenzaRate(Frequenza.mensile, DateTime(2026, 10, 31));
    final piano = PianoRate(
      id: 'p',
      nome: 'Klarna (3 rate)',
      rataCent: 4990,
      frequenza: mensile,
      inizio: DateTime(2026, 10, 31),
      fine: dataRata(mensile, DateTime(2026, 10, 31), 3),
      pagamenti: [DateTime(2026, 10, 31)],
      oggi: DateTime(2026, 12, 10),
    );
    // il 31 non esiste a novembre: la rata cade il 30
    expect(piano.date, [DateTime(2026, 10, 31), DateTime(2026, 11, 30), DateTime(2026, 12, 31)]);
    expect(piano.totali, 3);
    expect(piano.pagate, 2); // la rata del 30 novembre e' passata anche se non collegata
    expect(piano.rimanenti, 1);
    expect(piano.residuoCent, 4990);
    expect(piano.prossima, DateTime(2026, 12, 31));
    expect(piano.finito, isFalse);

    final finito = PianoRate(
      id: 'f',
      nome: 'Scalapay',
      rataCent: 3000,
      frequenza: frequenzaRate(Frequenza.mensile, DateTime(2026, 9, 2)),
      inizio: DateTime(2026, 9, 2),
      fine: DateTime(2026, 11, 2),
      oggi: DateTime(2026, 12, 10),
    );
    expect(finito.finito, isTrue);
    expect(finito.residuoCent, 0);

    final quadro = rateInCorso([finito, piano]);
    expect(quadro.piani.map((p) => p.id), ['p']);
    expect(quadro.residuoCent, 4990);
    expect(quadro.rateRimanenti, 1);
    expect(quadro.alMeseCent, 4990);
    expect(quadro.ultimaRata, DateTime(2026, 12, 31));
  });
}
