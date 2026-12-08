import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:gestione_fondi/dati/schema.dart';
import 'package:gestione_fondi/dati/sincronizzazione.dart';
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Registra le scritture che andrebbero a Supabase; puo' simulare errori.
class ScrittoreFinto implements ScrittoreRemoto {
  final chiamate = <String>[];
  Object? Function(String tabella, Map<String, dynamic>? valori)? errore;

  void _forse(String tabella, Map<String, dynamic>? valori) {
    final e = errore?.call(tabella, valori);
    if (e != null) throw e;
  }

  @override
  Future<void> upsert(String tabella, Map<String, dynamic> valori) async {
    _forse(tabella, valori);
    chiamate.add('upsert $tabella');
  }

  @override
  Future<void> aggiorna(String tabella, String id, Map<String, dynamic> valori) async {
    _forse(tabella, valori);
    chiamate.add('aggiorna $tabella ${valori.keys.toList()..sort()}');
  }

  @override
  Future<void> elimina(String tabella, String id) async {
    _forse(tabella, null);
    chiamate.add('elimina $tabella');
  }
}

void main() {
  late Directory cartella;
  late PowerSyncDatabase db;
  late Archivio archivio;
  const utente = '11111111-1111-1111-1111-111111111111';
  final csv = File('../pacchetti/fondi_core/test/dati/revolut_it_esempio.csv').readAsStringSync();
  final esito = leggiEstrattoRevolut(csv, contiPropri: ['MARIO ROSSI & ANNA BIANCHI']);

  setUp(() async {
    cartella = await Directory.systemTemp.createTemp('archivio_test');
    db = PowerSyncDatabase(schema: schema, path: '${cartella.path}/prova.db');
    await db.initialize();
    archivio = Archivio(db, utenteId: () => utente);
  });

  tearDown(() async {
    await db.close();
    await cartella.delete(recursive: true);
  });

  /// Lo spazio personale nasce sul server e arriva con la sincronizzazione:
  /// qui lo simuliamo scrivendolo direttamente e svuotando la coda di invio.
  Future<String> spazioPersonale() async {
    const id = '99999999-0000-0000-0000-000000000001';
    await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
        [id, utente]);
    await inviaModifiche(db, ScrittoreFinto());
    return id;
  }

  test('primo avvio, import Revolut e saldi uguali a quelli della banca', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final cointestato = await archivio.creaConto(
        spaceId: coppia, nome: 'Revolut cointestato', tipo: 'corrente', istituto: 'Revolut');
    final mio = await archivio.creaConto(
        spaceId: personale, nome: 'Revolut personale', tipo: 'corrente', istituto: 'Revolut');
    final salvadanaio = await archivio.creaConto(
        spaceId: personale, nome: 'Salvadanaio Revolut', tipo: 'salvadanaio', istituto: 'Revolut');

    final spazi = await archivio.spazi().first;
    expect(spazi.map((s) => s.nome), ['Coppia', 'Personale']);
    expect(spazi.first.condiviso, isTrue);

    final r = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio, ProdottoRevolut.risparmi: salvadanaio},
      nomeFile: 'estratto.csv',
    );
    expect(r.importati, 14);
    expect(r.giaPresenti, 0);
    expect(r.saldiImpostati, 2);

    final conti = {for (final c in await archivio.conti().first) c.id: c};
    expect(conti[mio]!.saldoCent, 20801); // saldo finale dell'estratto
    expect(conti[salvadanaio]!.saldoCent, 0);
    expect(conti[cointestato]!.saldoCent, 0);
    expect(conti[cointestato]!.spazioCondiviso, isTrue);
    expect(conti[mio]!.spazioCondiviso, isFalse);

    // stesso file di nuovo: nessun doppione, saldi invariati
    final di2 = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio, ProdottoRevolut.risparmi: salvadanaio},
      nomeFile: 'estratto.csv',
    );
    expect(di2.importati, 0);
    expect(di2.giaPresenti, 14);
    expect(di2.saldiImpostati, 0);
    expect((await archivio.conti().first).firstWhere((c) => c.id == mio).saldoCent, 20801);

    final movimenti = await archivio.movimenti().first;
    expect(movimenti, hasLength(14));
    final canone = movimenti.firstWhere((m) => m.descrizione == 'Canone piano Metal');
    expect(canone.importoCent, -999);
    expect(canone.categorie, isEmpty); // il nome arriva con le categorie sincronizzate
    expect(movimenti.where((m) => m.tipo == 'giroconto'), isNotEmpty);

    final totali = await archivio.totaliMese(DateTime(2026, 11)).first;
    var entrate = 0, uscite = 0;
    for (final m in esito.movimenti) {
      if (m.tipo == TipoMovimento.entrata) entrate += m.importoCent;
      if (m.tipo == TipoMovimento.uscita || m.tipo == TipoMovimento.rimborso) uscite -= m.importoCent;
    }
    expect(totali.entrateCent, entrate);
    expect(totali.usciteCent, uscite);
    expect(totali.entrateCent, 180000);
    expect((await archivio.totaliMese(DateTime(2026, 10)).first).usciteCent, 0);
  });

  test('la coda di invio rispetta l\'ordine e salta solo i dati rifiutati', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    await archivio.creaConto(spaceId: coppia, nome: 'Revolut cointestato', tipo: 'corrente');
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );

    // un errore di rete lascia tutto in coda (PowerSync riprovera')
    final scrittore = ScrittoreFinto()..errore = (t, v) => const SocketException('rete assente');
    await expectLater(inviaModifiche(db, scrittore), throwsA(isA<SocketException>()));
    expect(await db.getNextCrudTransaction(), isNotNull);

    // un dato rifiutato dal server viene segnalato e la coda prosegue
    final rifiutati = <String>[];
    scrittore.errore = (t, v) => t == 'transactions' && v?['descrizione'] == 'Google'
        ? const PostgrestException(message: 'violazione', code: '23514')
        : null;
    await inviaModifiche(db, scrittore, rifiuti: (voce, _) => rifiutati.add(voce.table));
    expect(rifiutati, ['transactions']);
    expect(await db.getNextCrudTransaction(), isNull);

    final c = scrittore.chiamate;
    expect(c.first, 'upsert spaces');
    expect(c.indexOf('upsert spaces'), lessThan(c.indexOf('upsert accounts')));
    // solo le colonne cambiate (il saldo di partenza del conto di prova e' 0, come quello creato)
    expect(c, contains('aggiorna accounts [data_saldo_iniziale]'));
    expect(c.indexOf('upsert import_batches'), lessThan(c.indexOf('upsert transactions')));
    expect(c.indexOf('upsert transactions'), lessThan(c.indexOf('upsert transaction_splits')));
    expect(c.where((x) => x == 'upsert transactions'), hasLength(11)); // 12 del conto meno quello rifiutato
  });

  test('errori definitivi e temporanei', () {
    for (final codice in ['23505', '23503', '22P02', '42501', 'P0001', 'PGRST204']) {
      expect(erroreDefinitivo(codice), isTrue, reason: codice);
    }
    for (final codice in [null, '08006', '57014', '40001', 'PGRST301']) {
      expect(erroreDefinitivo(codice), isFalse, reason: codice);
    }
  });
}
