// Le letture piu' usate (conti, categorie, spazi, totali del mese) sono
// condivise tra le schermate: una lettura sola, aggiornata per tutti.
import 'aiuti/tutto_archivio.dart';

void main() {
  preparaBanco();

  test('conti: due schermate ricevono la stessa lettura e lo stesso aggiornamento', () async {
    final personale = await spazioPersonale();
    await archivio.creaConto(spaceId: personale, nome: 'Conto', tipo: 'corrente');
    final a = <List<Conto>>[];
    final b = <List<Conto>>[];
    final s1 = archivio.conti().listen(a.add);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final s2 = archivio.conti().listen(b.add);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(a, hasLength(1));
    expect(b, hasLength(1));
    expect(identical(a.single, b.single), isTrue, reason: 'stessa lettura, non due');

    await archivio.creaConto(spaceId: personale, nome: 'Salvadanaio', tipo: 'risparmio');
    for (var i = 0; i < 40 && b.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(a.last.map((c) => c.nome), containsAll(['Conto', 'Salvadanaio']));
    expect(identical(a.last, b.last), isTrue);
    await s1.cancel();
    await s2.cancel();

    // nessuno ascolta piu': la volta dopo si rilegge dal database
    expect((await archivio.conti().first).map((c) => c.nome), containsAll(['Conto', 'Salvadanaio']));
  });

  test('totali del mese: stesso mese condiviso anche con giorni diversi, mesi diversi separati', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Conto', tipo: 'corrente');
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 1200,
      data: DateTime(2026, 11, 10),
      descrizione: 'Spesa',
    );
    final inizio = archivio.totaliMese(DateTime(2026, 11, 1));
    final meta = archivio.totaliMese(DateTime(2026, 11, 15));
    final dicembre = archivio.totaliMese(DateTime(2026, 12, 1));
    final valori = await Future.wait([inizio.first, meta.first, dicembre.first]);
    expect(valori[0].usciteCent, 1200);
    expect(valori[1].usciteCent, 1200);
    expect(valori[2].usciteCent, 0);
  });
}
