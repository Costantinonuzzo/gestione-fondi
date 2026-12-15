// Letture condivise tra le schermate (dati/condiviso.dart).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestione_fondi/dati/condiviso.dart';

void main() {
  /// Una "lettura del database" finta: conta quante volte viene aperta e chiusa.
  ({FlussoCondiviso<int> condiviso, List<StreamController<int>> aperte, List<int> chiuse}) banco() {
    final aperte = <StreamController<int>>[];
    final chiuse = <int>[];
    final condiviso = FlussoCondiviso<int>(() {
      final c = StreamController<int>();
      final n = aperte.length;
      c.onCancel = () => chiuse.add(n);
      aperte.add(c);
      return c.stream;
    });
    return (condiviso: condiviso, aperte: aperte, chiuse: chiuse);
  }

  test('una lettura sola per tanti ascolti, l\'ultimo valore subito a chi arriva dopo', () async {
    final b = banco();
    final primo = <int>[];
    final a1 = b.condiviso.flusso.listen(primo.add);
    await pumpEventQueue();
    expect(b.aperte, hasLength(1));
    b.aperte.single.add(1);
    await pumpEventQueue();
    expect(primo, [1]);

    final secondo = <int>[];
    final a2 = b.condiviso.flusso.listen(secondo.add);
    await pumpEventQueue();
    expect(b.aperte, hasLength(1), reason: 'il secondo ascolto non apre un\'altra lettura');
    expect(secondo, [1], reason: 'riceve subito il valore gia\' letto');
    expect(b.condiviso.ascolti, 2);

    b.aperte.single.add(2);
    await pumpEventQueue();
    expect(primo, [1, 2]);
    expect(secondo, [1, 2]);

    await a1.cancel();
    expect(b.chiuse, isEmpty, reason: 'resta aperta finche\' qualcuno ascolta');
    await a2.cancel();
    expect(b.chiuse, [0]);
    expect(b.condiviso.ascolti, 0);
  });

  test('dopo l\'ultimo ascolto si riparte dal database, senza valori vecchi', () async {
    final b = banco();
    final a = b.condiviso.flusso.listen((_) {});
    await pumpEventQueue();
    b.aperte.single.add(7);
    await pumpEventQueue();
    await a.cancel();

    final dopo = <int>[];
    final a2 = b.condiviso.flusso.listen(dopo.add);
    await pumpEventQueue();
    expect(b.aperte, hasLength(2));
    expect(dopo, isEmpty, reason: 'il 7 di prima potrebbe essere vecchio');
    b.aperte.last.add(8);
    await pumpEventQueue();
    expect(dopo, [8]);
    expect((await b.condiviso.flusso.first), 8);
    await a2.cancel();
  });

  test('gli errori arrivano a tutti e la lettura continua', () async {
    final b = banco();
    final errori = <Object>[];
    final valori = <int>[];
    final a1 = b.condiviso.flusso.listen((_) {}, onError: errori.add);
    final a2 = b.condiviso.flusso.listen(valori.add, onError: errori.add);
    await pumpEventQueue();
    b.aperte.single.addError(StateError('disco pieno'));
    b.aperte.single.add(3);
    await pumpEventQueue();
    expect(errori, hasLength(2));
    expect(valori, [3]);
    await a1.cancel();
    await a2.cancel();
  });

  test('per chiave: una lettura per mese, chiusa quando nessuno guarda quel mese', () async {
    final aperte = <String, StreamController<int>>{};
    final flussi = FlussiCondivisi<String, int>((mese) {
      final c = StreamController<int>();
      aperte[mese] = c;
      return c.stream;
    });
    final novembre = <int>[];
    final a1 = flussi.flusso('2026-11').listen(novembre.add);
    final a2 = flussi.flusso('2026-11').listen((_) {});
    final a3 = flussi.flusso('2026-12').listen((_) {});
    await pumpEventQueue();
    expect(aperte.keys, unorderedEquals(['2026-11', '2026-12']));
    aperte['2026-11']!.add(5);
    await pumpEventQueue();
    expect(novembre, [5]);

    await a1.cancel();
    await a2.cancel();
    expect(flussi.chiavi, ['2026-12']);
    await a3.cancel();
    expect(flussi.chiavi, isEmpty);
  });
}
