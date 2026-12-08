import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

Viaggio _londra({int? budget = 150000}) => Viaggio(
      id: 'v1',
      spaceId: 's',
      nome: 'Londra',
      dal: DateTime(2027, 3, 10),
      al: DateTime(2027, 3, 14),
      budgetCent: budget,
      valuta: 'GBP',
      cambio: 0.85,
    );

SpesaViaggio _s(int giorno, int cent, String? cat) => SpesaViaggio(
      transactionId: 't$giorno$cent',
      data: DateTime(2027, 3, giorno),
      importoCent: cent,
      descrizione: 'x',
      categoria: cat,
    );

void main() {
  test('viaggio: giorni, stato, cambio', () {
    final v = _londra();
    expect(v.giorni, 5);
    expect(v.stato(DateTime(2027, 3, 9)), StatoViaggio.futuro);
    expect(v.stato(DateTime(2027, 3, 14, 23)), StatoViaggio.inCorso);
    expect(v.stato(DateTime(2027, 3, 15)), StatoViaggio.finito);
    expect(v.conValuta, isTrue);
    expect(v.inEuro(8500), 10000); // 85 sterline = 100 euro
    expect(v.inValuta(10000), 8500);
    expect(formattaValuta(4550, 'GBP'), '45,50 GBP');
    expect(formattaValuta(120000, 'JPY'), '1.200 JPY');
    expect(formattaValuta(4550, 'EUR'), '45,50 €');
  });

  test('riepilogo durante il viaggio: media, restante, al giorno', () {
    final r = RiepilogoViaggio(
      _londra(),
      [
        _s(10, 40000, 'Viaggi'),
        _s(11, 20000, 'Ristorazione'),
        _s(11, 6000, 'Ristorazione'),
        _s(12, -1000, 'Viaggi')
      ],
      oggi: DateTime(2027, 3, 12, 18),
    );
    expect(r.totaleCent, 65000);
    expect(r.giorniPassati, 3);
    expect(r.mediaGiornoCent, 21667);
    expect(r.restanteCent, 85000);
    expect(r.alGiornoCent, 28333); // 850 euro per 3 giorni (12, 13, 14)
    expect(r.perCategoria, [('Viaggi', 39000), ('Ristorazione', 26000)]);
    expect(r.spese.first.data, DateTime(2027, 3, 12));
    expect(avvisiViaggi([r]), isEmpty);
  });

  test('avvisi del budget all\'80% e al 100%', () {
    final quasi = RiepilogoViaggio(_londra(), [_s(10, 135000, null)], oggi: DateTime(2027, 3, 11));
    var a = avvisiViaggi([quasi]);
    expect(a.single.chiave, 'viaggio:v1:80');
    expect(a.single.titolo, 'Londra: usato il 90% del budget');
    expect(a.single.testo, contains('al giorno'));
    final oltre = RiepilogoViaggio(_londra(), [_s(10, 160000, null)], oggi: DateTime(2027, 3, 20));
    a = avvisiViaggi([oltre]);
    expect(a.single.chiave, 'viaggio:v1:100');
    expect(a.single.testo, contains('in più'));
    final futuro = RiepilogoViaggio(_londra(), [_s(10, 160000, null)], oggi: DateTime(2027, 3, 1));
    expect(avvisiViaggi([futuro]), isEmpty);
    expect(avvisiViaggi([RiepilogoViaggio(_londra(budget: null), [], oggi: DateTime(2027, 3, 12))]), isEmpty);
  });
}
