import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestione_fondi/dati/cifratura.dart';
import 'package:gestione_fondi/dati/schema.dart';
import 'package:powersync/powersync.dart';

class _CustodeFinto implements CustodeChiave {
  String? chiave;
  bool rotto = false;
  @override
  Future<String?> leggi() async {
    if (rotto) throw Exception('portachiavi rotto');
    return chiave;
  }

  @override
  Future<void> scrivi(String c) async {
    if (rotto) throw Exception('portachiavi rotto');
    chiave = c;
  }
}

void main() {
  late Directory cartella;
  late String percorso;
  setUp(() {
    cartella = Directory.systemTemp.createTempSync('cifratura');
    percorso = '${cartella.path}/gestione_fondi.db';
  });
  tearDown(() => cartella.deleteSync(recursive: true));

  Future<PowerSyncDatabase> apri(EncryptionOptions? cifratura) async {
    final db = PowerSyncDatabase(schema: schema, path: percorso, encryption: cifratura);
    await db.initialize();
    return db;
  }

  Future<void> scriviConto(PowerSyncDatabase db, String nome) => db.execute(
    "INSERT INTO accounts (id, space_id, nome, tipo, valuta, created_at) VALUES (uuid(), 's', ?, 'corrente', 'EUR', datetime())",
    [nome],
  );

  test('database nuovo: nasce cifrato e si riapre con la stessa chiave', () async {
    final custode = _CustodeFinto();
    final db = await apri(await preparaCifratura(percorso, custode));
    await scriviConto(db, 'Cointestato');
    await db.close();

    expect(custode.chiave, hasLength(64));
    expect(statoFile(percorso), StatoFile.cifrato);
    final grezzo = File(percorso).readAsBytesSync();
    expect(String.fromCharCodes(grezzo).contains('Cointestato'), isFalse);

    final db2 = await apri(await preparaCifratura(percorso, custode));
    final r = await db2.getAll('SELECT nome FROM accounts');
    expect(r.single['nome'], 'Cointestato');
    await db2.close();
  });

  test('database in chiaro di chi aveva gia\' l\'app: cifrato sul posto senza perdere nulla', () async {
    final vecchio = await apri(null);
    await scriviConto(vecchio, 'Personale');
    await vecchio.close();
    expect(statoFile(percorso), StatoFile.inChiaro);

    final custode = _CustodeFinto();
    final db = await apri(await preparaCifratura(percorso, custode));
    expect(statoFile(percorso), StatoFile.cifrato);
    final r = await db.getAll('SELECT nome FROM accounts');
    expect(r.single['nome'], 'Personale');
    // le modifiche non ancora inviate restano in coda
    final coda = await db.getAll('SELECT * FROM ps_crud');
    expect(coda, isNotEmpty);
    await db.close();
  });

  test('chiave persa: il file illeggibile si toglie e si riparte (i dati tornano dal server)', () async {
    final db = await apri(await preparaCifratura(percorso, _CustodeFinto()));
    await scriviConto(db, 'Cointestato');
    await db.close();

    final nuovo = _CustodeFinto();
    final db2 = await apri(await preparaCifratura(percorso, nuovo));
    expect(nuovo.chiave, isNotNull);
    expect(await db2.getAll('SELECT * FROM accounts'), isEmpty);
    await db2.close();
    expect(statoFile(percorso), StatoFile.cifrato);
  });

  test('portachiavi rotto con database in chiaro: l\'app parte lo stesso, in chiaro', () async {
    final vecchio = await apri(null);
    await scriviConto(vecchio, 'Personale');
    await vecchio.close();

    final custode = _CustodeFinto()..rotto = true;
    expect(await preparaCifratura(percorso, custode), isNull);
    expect(statoFile(percorso), StatoFile.inChiaro);
  });

  test('portachiavi che non restituisce piu\' la chiave di un database cifrato: si riparte dal server', () async {
    final custode = _CustodeFinto();
    final db = await apri(await preparaCifratura(percorso, custode));
    await scriviConto(db, 'Cointestato');
    await db.close();

    custode.rotto = true;
    final cifratura = await preparaCifratura(percorso, custode);
    expect(cifratura, isNull, reason: 'non riesce nemmeno a salvare una chiave nuova');
    expect(statoFile(percorso), StatoFile.assente);
  });

  test('lavoro in sfondo: usa solo la chiave salvata, non crea e non converte', () async {
    final custode = _CustodeFinto();
    expect(await cifraturaPerSfondo(percorso, custode), isNull);

    final vecchio = await apri(null);
    await vecchio.close();
    expect((await cifraturaPerSfondo(percorso, custode))!.cifratura, isNull);
    expect(statoFile(percorso), StatoFile.inChiaro);
    expect(custode.chiave, isNull);

    final cifratura = await preparaCifratura(percorso, custode);
    final sfondo = await cifraturaPerSfondo(percorso, custode);
    expect(sfondo!.cifratura!.key, cifratura!.key);

    custode.chiave = null;
    expect(await cifraturaPerSfondo(percorso, custode), isNull);
  });
}
