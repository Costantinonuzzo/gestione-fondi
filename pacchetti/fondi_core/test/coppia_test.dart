import 'package:fondi_core/fondi_core.dart';
import 'package:test/test.dart';

void main() {
  const io = PersonaCoppia(id: 'u1', nome: 'Tu', quota: 0.5, nomeBanca: 'Mario Rossi');
  const lei = PersonaCoppia(id: 'u2', nome: 'Anna', quota: 0.5, nomeBanca: 'ANNA BIANCHI');

  MovimentoComune m(String id, String data, int cent, String tipo, String descrizione, {String? da}) =>
      MovimentoComune(
        id: id,
        data: DateTime.parse(data),
        importoCent: cent,
        tipo: tipo,
        descrizione: descrizione,
        pagatoDa: da,
      );

  final movimenti = [
    m('1', '2026-12-01', 100000, 'entrata', 'Trasferimento da MARIO ROSSI'),
    m('2', '2026-12-01', 60000, 'entrata', 'Bonifico da Anna Bianchi'),
    m('3', '2026-12-03', -8000, 'uscita', 'Esselunga'),
    m('4', '2026-12-04', -20000, 'giroconto', 'Trasferimento a MARIO ROSSI'), // prelievo
    m('5', '2026-12-05', 500, 'rimborso', 'Rimborso Amazon'),
    m('6', '2026-12-06', 1200, 'entrata', 'Cashback'), // non si sa di chi
    m('7', '2026-12-07', 5000, 'entrata', 'Contanti', da: 'u2'), // indicato a mano
    m('8', '2026-11-20', 30000, 'entrata', 'Trasferimento da MARIO ROSSI'), // fuori periodo
    m('9', '2026-12-08', -1000, 'uscita', 'MARIO ROSSI & ANNA BIANCHI'), // il cointestato, non una persona
  ];
  final voci = [
    VoceDivisione(
        id: 'v1',
        tipo: 'spesa_condivisa',
        userId: 'u2',
        importoCent: 4000,
        data: DateTime(2026, 12, 2),
        descrizione: 'Cena'),
    VoceDivisione(
        id: 'v2',
        tipo: 'spesa_personale',
        userId: 'u1',
        importoCent: 1500,
        data: DateTime(2026, 12, 3),
        descrizione: 'Libro'),
    VoceDivisione(
        id: 'v3',
        tipo: 'pareggio',
        userId: 'u2',
        versoUserId: 'u1',
        importoCent: 2000,
        data: DateTime(2026, 12, 9)),
    VoceDivisione(
        id: 'v4',
        tipo: 'pareggio',
        userId: 'u2',
        versoUserId: 'u3',
        importoCent: 999,
        data: DateTime(2026, 12, 9)),
  ];

  test('contributi, quote e chi deve a chi', () {
    final b = BilancioCoppia.calcola(
      persone: [io, lei],
      movimenti: movimenti,
      voci: voci,
      dal: DateTime(2026, 12, 1),
      al: DateTime(2026, 12, 31),
    );
    // io: +1000 versato, -200 prelevato, -15 spesa personale, -20 pareggio ricevuto = 765
    expect(b.messoDa('u1'), 76500);
    // lei: +600 versato, +50 contanti, +40 cena, +20 pareggio dato = 710
    expect(b.messoDa('u2'), 71000);
    expect(b.totale, 147500);
    expect(b.quotaDi('u1'), 73750);
    expect(b.differenza('u1'), 2750);
    expect(b.differenza('u2'), -2750);
    final p = b.pareggio!;
    expect((p.da.id, p.a.id, p.importoCent, p.versamentoComuneCent), ('u2', 'u1', 2750, 5500));
    expect(b.daAttribuire.map((x) => x.id), ['6']);
    expect(b.contributi.map((c) => c.origineId).toSet(), {'1', '2', '4', '7', 'v1', 'v2', 'v3'});
  });

  test('quote diverse, senza periodo, e in pari', () {
    final b = BilancioCoppia.calcola(
      persone: const [
        PersonaCoppia(id: 'u1', nome: 'Tu', quota: 60, nomeBanca: 'Mario Rossi'),
        PersonaCoppia(id: 'u2', nome: 'Anna', quota: 40, nomeBanca: 'Anna Bianchi'),
      ],
      movimenti: [
        m('1', '2026-12-01', 60000, 'entrata', 'MARIO ROSSI'),
        m('2', '2026-12-01', 40000, 'entrata', 'ANNA BIANCHI')
      ],
      voci: const [],
    );
    expect(b.persone.map((p) => p.quota), [0.6, 0.4]);
    expect(b.differenza('u1'), 0);
    expect(b.pareggio, isNull);
  });

  test('quote mancanti: parti uguali; il nome deve essere intero', () {
    final persone = conQuoteValide(const [
      PersonaCoppia(id: 'a', nome: 'A', quota: 0),
      PersonaCoppia(id: 'b', nome: 'B', quota: 0),
    ]);
    expect(persone.map((p) => p.quota), [0.5, 0.5]);
    const anna = PersonaCoppia(id: 'x', nome: 'Anna', quota: 0.5, nomeBanca: 'Anna');
    expect(anna.nominataIn('Bonifico da ANNA'), isTrue);
    expect(anna.nominataIn('Bonifico da Annalisa'), isFalse);
    const vuota = PersonaCoppia(id: 'y', nome: 'Y', quota: 0.5);
    expect(vuota.nominataIn('qualsiasi'), isFalse);
  });
  test('quote in proporzione ai redditi', () {
    expect(quotaDaRedditi(210000, 140000), 60);
    expect(quotaDaRedditi(180000, 120000), 60);
    expect(quotaDaRedditi(100000, 200000), 33.3);
    expect(quotaDaRedditi(0, 0), 50);
    expect(quotaDaRedditi(150000, -1), 100);
  });

  test('resoconto del mese: spese comuni, categorie, chi ha messo cosa, pareggio ad oggi', () {
    final delMese = BilancioCoppia.calcola(
      persone: [io, lei],
      movimenti: movimenti,
      voci: voci,
      dal: DateTime(2026, 12, 1),
      al: DateTime(2026, 12, 31),
    );
    final daSempre = BilancioCoppia.calcola(persone: [io, lei], movimenti: movimenti, voci: voci);
    final r = resocontoCoppia(
      mese: DateTime(2026, 12, 15),
      spese: [
        SpesaComune(DateTime(2026, 12, 3), 8000, 'Alimentari'),
        SpesaComune(DateTime(2026, 12, 2), 4000, 'Pagate da uno di voi'),
        SpesaComune(DateTime(2026, 12, 5), -500, 'Alimentari'),
        SpesaComune(DateTime(2026, 12, 8), 1000, 'Casa'),
        SpesaComune(DateTime(2026, 11, 10), 10000, 'Alimentari'),
        SpesaComune(DateTime(2026, 10, 10), 99999, 'Alimentari'),
      ],
      delMese: delMese,
      daSempre: daSempre,
    );
    expect(r.mese, DateTime(2026, 12));
    expect(r.speseCent, 12500);
    expect(r.speseMesePrimaCent, 10000);
    expect(r.variazione, closeTo(0.25, 1e-9));
    expect(r.perCategoria.map((c) => '${c.$1} ${c.$2}'), [
      'Alimentari 7500',
      'Pagate da uno di voi 4000',
      'Casa 1000',
    ]);
    expect(r.messo, {'u1': 76500, 'u2': 71000});
    // da sempre io ho messo anche i 300 di novembre
    expect(r.pareggio!.da.id, 'u2');
    expect(r.pareggio!.importoCent, 17750);

    final a = avvisoResocontoCoppia(r, io: 'u1')!;
    expect(a.chiave, 'coppia:2026-12');
    expect(a.tipo, TipoAvviso.resocontoCoppia);
    expect(a.titolo, 'Resoconto di coppia di dicembre');
    expect(a.testo, contains('Avete speso 125,00'));
    expect(a.testo, contains('+25% su novembre'));
    expect(a.testo, contains('Anna ti deve 177,50'));
    expect(avvisoResocontoCoppia(r, io: 'u2')!.testo, contains('devi 177,50'));

    final vuoto = resocontoCoppia(
      mese: DateTime(2027, 3),
      spese: const [],
      delMese: BilancioCoppia.calcola(persone: [io, lei], movimenti: const [], voci: const []),
      daSempre: daSempre,
    );
    expect(vuoto.vuoto, isTrue);
    expect(avvisoResocontoCoppia(vuoto, io: 'u1'), isNull);
  });

  test('regole delle spese di coppia automatiche: lettura, categoria col ramo, scadenza, testo, data', () {
    expect(RegolaCoppia.daRiga({'id': 'r0', 'space_id': 's', 'azioni': '{"category_id": "c"}'}), isNull);
    expect(
      RegolaCoppia.daRiga(
          {'id': 'r0', 'space_id': 's', 'azioni': '{"coppia": "spesa_condivisa"}', 'condizioni': '{}'}),
      isNull,
    );
    final casa = RegolaCoppia.daRiga({
      'id': 'r1',
      'space_id': 's',
      'azioni': '{"coppia": "spesa_condivisa"}',
      'condizioni': '{"category_id": "casa", "dal": "2026-12-01"}',
    })!;
    expect(casa.condizioni, {'category_id': 'casa', 'dal': '2026-12-01'});
    expect(
      casa.corrisponde(data: DateTime(2026, 12, 3), categorie: {'affitto', 'casa'}, descrizione: 'Bonifico'),
      isTrue,
    );
    expect(
      casa.corrisponde(data: DateTime(2026, 11, 30), categorie: {'affitto', 'casa'}, descrizione: 'Bonifico'),
      isFalse,
    );
    expect(casa.corrisponde(data: DateTime(2026, 12, 3), categorie: {'svago'}, descrizione: 'Casa'), isFalse);

    final luce = RegolaCoppia(id: 'r2', spaceId: 's', dal: DateTime(2026), recurrenceId: 'enel');
    expect(luce.corrisponde(data: DateTime(2026, 5, 1), categorie: {}, recurrenceId: 'enel', descrizione: ''),
        isTrue);
    expect(luce.corrisponde(data: DateTime(2026, 5, 1), categorie: {}, recurrenceId: 'tim', descrizione: ''),
        isFalse);

    final spesa = RegolaCoppia(id: 'r3', spaceId: 's', dal: DateTime(2026), testo: 'esselunga');
    expect(spesa.corrisponde(data: DateTime(2026, 5, 1), categorie: {}, descrizione: 'ESSELUNGA MILANO'),
        isTrue);
    expect(spesa.corrisponde(data: DateTime(2026, 5, 1), categorie: {}, descrizione: 'Coop'), isFalse);
  });
}
