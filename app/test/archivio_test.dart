import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:local_auth/local_auth.dart' show LocalAuthExceptionCode;
import 'package:gestione_fondi/dati/abbonamenti.dart';
import 'package:gestione_fondi/dati/accantonamenti.dart';
import 'package:gestione_fondi/dati/aggiornamenti.dart';
import 'package:gestione_fondi/dati/analisi.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:gestione_fondi/dati/avvisi.dart';
import 'package:gestione_fondi/dati/backup.dart';
import 'package:gestione_fondi/dati/backup_automatico.dart';
import 'package:gestione_fondi/dati/banca.dart';
import 'package:gestione_fondi/dati/blocco.dart';
import 'package:gestione_fondi/dati/consigli.dart';
import 'package:gestione_fondi/dati/coppia.dart';
import 'package:gestione_fondi/dati/detraibili.dart';
import 'package:gestione_fondi/dati/flusso.dart';
import 'package:gestione_fondi/dati/garanzie.dart';
import 'package:gestione_fondi/dati/giacenze.dart';
import 'package:gestione_fondi/dati/interessi_deposito.dart';
import 'package:gestione_fondi/dati/letture.dart';
import 'package:gestione_fondi/dati/notifiche.dart';
import 'package:gestione_fondi/dati/piani.dart';
import 'package:gestione_fondi/dati/piano_risparmio.dart';
import 'package:gestione_fondi/dati/previsione.dart';
import 'package:gestione_fondi/dati/registro.dart';
import 'package:gestione_fondi/dati/promemoria.dart';
import 'package:gestione_fondi/dati/resoconto.dart';
import 'package:gestione_fondi/dati/ricerca.dart';
import 'package:gestione_fondi/dati/scadenze.dart';
import 'package:gestione_fondi/dati/cambi.dart';
import 'package:gestione_fondi/dati/stagionalita.dart';
import 'package:gestione_fondi/dati/schema.dart';
import 'package:gestione_fondi/dati/scontrini.dart';
import 'package:gestione_fondi/dati/sincronizzazione.dart';
import 'package:gestione_fondi/dati/rate.dart';
import 'package:gestione_fondi/dati/spendibile.dart';
import 'package:gestione_fondi/dati/viaggi.dart';
import 'package:gestione_fondi/dati/widget_home.dart';
import 'package:powersync/powersync.dart';

import 'aiuti/ponte_finto.dart';

import 'package:gestione_fondi/dati/errori.dart';
import 'package:gestione_fondi/schermate/profilo.dart' show descriviSincronizzazione, testoUscita;
import 'package:gestione_fondi/schermate/stato_rete.dart' show testoStrisciaOffline;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:gestione_fondi/dati/segnalazioni.dart';

/// Registra le scritture che andrebbero a Supabase; puo' simulare errori.
class ScrittoreFinto implements ScrittoreRemoto {
  final chiamate = <String>[];
  final valori = <String, List<Map<String, dynamic>>>{};
  Object? Function(String tabella, Map<String, dynamic>? valori)? errore;

  void _forse(String tabella, Map<String, dynamic>? valori) {
    final e = errore?.call(tabella, valori);
    if (e != null) throw e;
  }

  @override
  Future<void> upsert(String tabella, Map<String, dynamic> valori) async {
    _forse(tabella, valori);
    chiamate.add('upsert $tabella');
    (this.valori[tabella] ??= []).add(valori);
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

/// Storage finto per gli scontrini.
class StorageFinto implements ArchivioFileRemoto {
  final file = <String, Uint8List>{};
  Object? errore;

  @override
  Future<void> carica(String percorso, Uint8List byte, String mime) async {
    if (errore != null) throw errore!;
    file[percorso] = byte;
  }

  @override
  Future<Uint8List> scarica(String percorso) async {
    if (errore != null) throw errore!;
    return file[percorso] ?? (throw StateError('non trovato'));
  }

  @override
  Future<void> elimina(String percorso) async {
    if (errore != null) throw errore!;
    file.remove(percorso);
  }
}

/// Impronta finta.
class BiometriaFinta implements Biometria {
  var esito = EsitoBiometria.riuscita;
  var chiamate = 0;

  @override
  String get nome => 'l\'impronta';

  @override
  Future<bool> disponibile() async => true;

  @override
  Future<EsitoBiometria> verifica(String motivo) async {
    chiamate++;
    return esito;
  }
}

/// Notifiche finte: registra cosa verrebbe mostrato o programmato.
class CanaleFinto implements CanaleNotifiche {
  CanaleFinto({required this.programmabile});

  @override
  final bool programmabile;
  final mostrate = <String>[];
  var programmate = <Promemoria>[];

  @override
  Future<void> inizializza() async {}

  @override
  Future<bool> chiediPermesso() async => true;

  @override
  Future<void> mostra(int id, String titolo, String testo, {bool avviso = false}) async =>
      mostrate.add('$titolo | $testo');

  @override
  Future<void> programma(List<Promemoria> promemoria) async => programmate = promemoria;
}

/// Versioni finte: risponde con [ultima] (null = non raggiungibile) e conta le letture.
class FonteFinta implements FonteVersioni {
  FonteFinta(this.numero);
  int? numero;
  var letture = 0;

  @override
  Future<VersioneDisponibile?> ultima() async {
    letture++;
    final n = numero;
    return n == null
        ? null
        : VersioneDisponibile(n, Uri.parse('https://github.com/esempio/releases/tag/build-$n'));
  }
}

var movimentiCorrenti = <VoceMovimento>[];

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
    await db.execute(
      "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)",
      [id, utente],
    );
    await inviaModifiche(db, ScrittoreFinto());
    return id;
  }

  test('primo avvio, import Revolut e saldi uguali a quelli della banca', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final cointestato = await archivio.creaConto(
      spaceId: coppia,
      nome: 'Revolut cointestato',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut personale',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    final salvadanaio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Salvadanaio Revolut',
      tipo: 'salvadanaio',
      istituto: 'Revolut',
    );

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

  test('categorizzazione: un movimento, i simili e i prossimi import', () async {
    // categorie di sistema come arrivano dalla sincronizzazione
    final abbonamenti = idCategoria('spesa.abbonamenti_digitali.streaming.musica');
    final stipendio = idCategoria('entrata.lavoro.lavoro_dipendente.stipendio');
    await db.writeTransaction((tx) async {
      for (final (id, parent, livello, tipo, nome) in [
        ('m1', null, 1, 'spesa', 'Altro'),
        ('m1c', 'm1', 2, 'spesa', 'Varie'),
        (idCategoria(CategoriePredefinite.daCategorizzare), 'm1c', 3, 'spesa', 'Da categorizzare'),
        ('m2', null, 1, 'spesa', 'Abbonamenti digitali'),
        ('m2c', 'm2', 2, 'spesa', 'Streaming'),
        (abbonamenti, 'm2c', 3, 'spesa', 'Musica'),
        ('e1', null, 1, 'entrata', 'Lavoro'),
        ('e1c', 'e1', 2, 'entrata', 'Lavoro dipendente'),
        (stipendio, 'e1c', 3, 'entrata', 'Stipendio'),
        (idCategoria(CategoriePredefinite.entrataVaria), 'e1c', 3, 'entrata', 'Varie'),
      ]) {
        await tx.execute(
          'INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, ?, ?, ?, ?)',
          [id, parent, livello, tipo, nome],
        );
      }
    });
    await inviaModifiche(db, ScrittoreFinto()); // sul server esistono gia'

    final albero = await archivio.categorie().first;
    expect(albero.nomeCompleto(abbonamenti), 'Abbonamenti digitali › Streaming › Musica');
    expect(albero.foglie('spesa').map((c) => c.nome), containsAll(['Musica', 'Da categorizzare']));
    expect(albero.foglie('spesa').map((c) => c.nome), isNot(contains('Streaming')));

    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );

    var movimenti = await archivio.movimenti().first;
    final daFare = movimenti.where((m) => m.daCategorizzare).length;
    expect(daFare, greaterThan(5));
    final google = movimenti.firstWhere((m) => m.descrizione == 'Google' && m.importoCent < 0);
    expect(google.daCategorizzare, isTrue);
    // le commissioni hanno gia' la loro categoria
    expect(movimenti.firstWhere((m) => m.descrizione == 'Canone piano Metal').daCategorizzare, isFalse);

    // un solo movimento
    await archivio.assegnaCategoria(google, abbonamenti);
    movimenti = await archivio.movimenti().first;
    expect(movimenti.firstWhere((m) => m.id == google.id).categoryId, abbonamenti);
    expect(movimenti.firstWhere((m) => m.id == google.id).categorie, 'Musica');

    // tutti i simili: il rimborso di Google Play e' una spesa negativa della stessa categoria
    final r = await archivio.creaRegolaEApplica(
      spaceId: personale,
      testo: 'google',
      categoryId: abbonamenti,
      tipoCategoria: 'spesa',
    );
    expect(r.aggiornati, 1);
    movimenti = await archivio.movimenti().first;
    expect(movimenti.firstWhere((m) => m.importoCent == 799).categoryId, abbonamenti);

    final s = await archivio.creaRegolaEApplica(
      spaceId: personale,
      testo: 'azienda esempio',
      categoryId: stipendio,
      tipoCategoria: 'entrata',
    );
    expect(s.aggiornati, 1);
    expect((await archivio.regole()).map((r) => r.testi.single), containsAll(['google', 'azienda esempio']));

    // le regole partono verso il server come JSON, non come testo
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    final regoleInviate = scrittore.valori['rules']!;
    expect(regoleInviate.first['condizioni'], isA<Map<String, dynamic>>());
    expect(regoleInviate.first['azioni'], {'category_id': abbonamenti});

    // un nuovo conto con lo stesso estratto: le regole lavorano da sole
    final altro = await archivio.creaConto(spaceId: personale, nome: 'Prova', tipo: 'corrente');
    final nuovo = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: altro},
      nomeFile: 'estratto.csv',
    );
    expect(nuovo.categorizzati, 3); // Google, rimborso Google Play, stipendio
  });

  test('scadenze: proposte dai movimenti, pagamenti collegati, import, eliminazione', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    final scadenze = ArchivioScadenze(db, utenteId: () => utente, oggi: () => DateTime(2026, 12, 8));
    var n = 0;
    Future<void> movimento(
      String data,
      int cent,
      String descrizione, {
      String tipo = 'uscita',
      String? note,
    }) => db.execute(
      'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, importo_eur_cent, '
      "descrizione, note) VALUES (?, ?, ?, ?, 'registrato', ?, ?, ?, ?, ?)",
      ['t${n++}', personale, conto, tipo, data, cent, cent, descrizione, note],
    );
    for (final m in ['08', '09', '10', '11']) {
      await movimento('2026-$m-12', -799, 'Google');
      await movimento('2026-$m-01', -65000, 'Mario Bianchi', note: 'Affitto $m');
    }
    await movimento('2026-07-20', -8540, 'Enel Energia');
    await movimento('2026-09-19', -10210, 'Enel Energia');
    await movimento('2026-11-20', -9330, 'Enel Energia');

    final proposte = await scadenze.proposte();
    expect(proposte.map((p) => p.nome).toSet(), {'Google', 'Mario Bianchi', 'Enel Energia'});
    final google = proposte.firstWhere((p) => p.nome == 'Google');

    final (idGoogle, collegati) = await scadenze.salva(
      spaceId: personale,
      tipo: 'abbonamento',
      nome: 'Google One',
      importoCent: google.importoCent,
      importoStimato: false,
      frequenza: google.frequenza,
      inizio: google.prossima!,
      accountId: conto,
      testo: google.testo,
      movimentiDaCollegare: google.movimenti,
    );
    expect(collegati, 4);

    // affitto inserito a mano: il testo si trova nelle note dei bonifici
    final (_, affitti) = await scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -65000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 12, 1),
      accountId: conto,
      testo: 'affitto',
    );
    expect(affitti, 4);

    var elenco = await scadenze.scadenze().first;
    // per prossima data: l'affitto del 1 dicembre non risulta pagato e viene prima
    expect(elenco.map((x) => x.nome), ['Affitto', 'Google One']);
    final g = elenco[1];
    expect(g.stato.stato, StatoPagamento.inRegola);
    expect(g.stato.prossima, DateTime(2026, 12, 12));
    expect(g.numeroPagamenti, 4);
    expect(g.conto, 'Revolut personale');
    expect(g.mensileCent, -799);
    expect(elenco[0].stato.stato, StatoPagamento.daVerificare);
    expect(elenco[0].stato.scadenzaAperta, DateTime(2026, 12, 1));

    // non vengono piu' proposte
    expect((await scadenze.proposte()).map((p) => p.nome), ['Enel Energia']);

    // l'import riconosce i pagamenti di Google
    final altro = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: conto},
      nomeFile: 'estratto.csv',
    );
    expect(altro.collegatiScadenze, 1); // la spesa Google, non il rimborso
    final pagamenti = await db.getAll('SELECT COUNT(*) AS n FROM transactions WHERE recurrence_id = ?', [
      idGoogle,
    ]);
    expect(pagamenti.single['n'], 5);

    // verso il server la regola di ricorrenza parte come testo RRULE
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori['recurrences']!.first['rrule'], 'FREQ=MONTHLY;BYMONTHDAY=12');

    await scadenze.elimina(idGoogle);
    elenco = await scadenze.scadenze().first;
    expect(elenco.map((x) => x.nome), ['Affitto']);
    final scollegati = await db.getAll('SELECT COUNT(*) AS n FROM transactions WHERE recurrence_id = ?', [
      idGoogle,
    ]);
    expect(scollegati.single['n'], 0);
  });

  test('grafici: spese per categoria del mese e andamento di 12 mesi', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    final r = await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: conto},
      nomeFile: 'estratto.csv',
    );
    expect(r.importati, 12);

    final spese = await archivio.spesePerCategoria(DateTime(2026, 11)).first;
    final totale = spese.values.fold<int>(0, (t, v) => t + v);
    final mese = await archivio.totaliMese(DateTime(2026, 11)).first;
    expect(totale, mese.usciteCent); // le barre sommano alle uscite del mese
    expect(spese[idCategoria(CategoriePredefinite.canoneConto)], 999);
    expect(await archivio.spesePerCategoria(DateTime(2026, 10)).first, isEmpty);

    final andamento = await archivio.andamento(oggi: DateTime(2026, 12, 8)).first;
    expect(andamento, hasLength(12));
    expect(andamento.first.$1, DateTime(2026, 1));
    expect(andamento.last.$1, DateTime(2026, 12));
    final novembre = andamento.firstWhere((x) => x.$1 == DateTime(2026, 11)).$2;
    expect(novembre.entrateCent, 180000);
    expect(novembre.usciteCent, mese.usciteCent);
    expect(andamento.where((x) => x.$1 != DateTime(2026, 11)).every((x) => x.$2.entrateCent == 0), isTrue);
  });

  test('resoconto Excel: stessi totali del cruscotto, filtro per spazio', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: conto},
      nomeFile: 'estratto.csv',
    );
    final (da, a) = periodoResoconto(1, oggi: DateTime(2026, 12, 8), meseInCorso: false);
    final spazi = await archivio.spazi().first;
    final r = await archivio.resoconto(da: da, a: a, spazio: spazi.firstWhere((s) => s.id == personale));
    final mese = await archivio.totaliMese(DateTime(2026, 11)).first;
    expect(r.mesi, [DateTime(2026, 11)]);
    expect(r.totale.entrate, mese.entrateCent);
    expect(r.totale.uscite, mese.usciteCent);
    expect(r.righe.map((x) => x.conto).toSet(), {'Revolut personale'});
    expect(r.righe.where((x) => x.tipo == 'giroconto'), isNotEmpty);

    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final soloCoppia = await archivio.resoconto(
      da: da,
      a: a,
      spazio: (await archivio.spazi().first).firstWhere((s) => s.id == coppia),
    );
    expect(soloCoppia.righe, isEmpty);
    final tutti = await archivio.resoconto(da: da, a: a);
    expect(tutti.righe, hasLength(r.righe.length));
    expect(tutti.spazio, 'Tutti gli spazi');
    expect(creaResocontoXlsx(tutti).length, greaterThan(1000));
  });

  test('budget del mese: speso nel ramo della categoria, limite riusato dopo averlo tolto', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: conto},
      nomeFile: 'estratto.csv',
    );
    // rami delle categorie dei costi bancari (come arrivano dal server)
    for (final (chiave, parent, livello) in [
      ('spesa.finanza', null, 1),
      ('spesa.finanza.costi_bancari', 'spesa.finanza', 2),
      (CategoriePredefinite.canoneConto, 'spesa.finanza.costi_bancari', 3),
      (CategoriePredefinite.commissioniBonifico, 'spesa.finanza.costi_bancari', 3),
      (CategoriePredefinite.commissioniPrelievo, 'spesa.finanza.costi_bancari', 3),
      (CategoriePredefinite.commissioniCambio, 'spesa.finanza.costi_bancari', 3),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave],
      );
    }
    final spese = await archivio.spesePerCategoria(DateTime(2026, 11)).first;
    final bancari = [
      CategoriePredefinite.canoneConto,
      CategoriePredefinite.commissioniBonifico,
      CategoriePredefinite.commissioniPrelievo,
      CategoriePredefinite.commissioniCambio,
    ].fold<int>(0, (t, k) => t + (spese[idCategoria(k)] ?? 0));
    expect(bancari, greaterThanOrEqualTo(999));

    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 11, 20));
    final ramo = idCategoria('spesa.finanza.costi_bancari');
    await piani.impostaLimite(spaceId: personale, categoryId: ramo, importoCent: 2000);
    await piani.impostaLimite(
      spaceId: personale,
      categoryId: idCategoria(CategoriePredefinite.canoneConto),
      importoCent: 500,
    );
    var b = await piani.budgetDelMese(personale);
    expect(b.mese, DateTime(2026, 11));
    expect(b.righe, hasLength(2));
    final riga = b.righe.firstWhere((r) => r.categoryId == ramo);
    expect(riga.andamento.spesoCent, bancari);
    expect(riga.nome, 'spesa.finanza › spesa.finanza.costi_bancari');
    final canone = b.righe.firstWhere((r) => r.categoryId != ramo);
    expect(canone.andamento.stato, StatoBudget.superato); // 9,99 € su 5 €
    expect(b.righe.first, canone, reason: 'prima le categorie piu\' vicine al limite');

    await piani.togliLimite(riga.id);
    expect((await piani.budgetDelMese(personale)).righe, hasLength(1));
    await piani.impostaLimite(spaceId: personale, categoryId: ramo, importoCent: 3000);
    final righe = await db.getAll(
      'SELECT id, importo_cent, deleted_at FROM budget_lines WHERE category_id = ?',
      [ramo],
    );
    expect(righe, hasLength(1));
    expect(righe.single['id'], riga.id);
    expect(righe.single['importo_cent'], 3000);
    expect(righe.single['deleted_at'], isNull);
    expect((await db.getAll('SELECT id FROM budgets')), hasLength(1));

    // a dicembre i limiti proposti guardano settembre, ottobre e novembre
    final dopo = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 8));
    expect((await dopo.suggerimenti(personale)).map((s) => s.$1.id), isNot(contains(ramo)));
    await piani.togliLimite(riga.id);
    for (final r in (await piani.budgetDelMese(personale)).righe) {
      await piani.togliLimite(r.id);
    }
    final proposte = await dopo.suggerimenti(personale);
    if (bancari >= 3000) {
      expect(proposte.map((s) => s.$1.id), contains(ramo));
    }

    // cosa arriva al server
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori['budgets']!.first['modello'], 'categorie');
    expect(scrittore.valori['budget_lines']!.first['riporto'], 0);
  });

  test('budget: affitto gia\' pagato non proiettato, bolletta attesa stimata dai pagamenti', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    for (final (chiave, parent, livello, natura) in [
      ('spesa.casa', null, 1, null),
      ('spesa.casa.abitazione', 'spesa.casa', 2, 'fissa'),
      ('spesa.casa.abitazione.affitto', 'spesa.casa.abitazione', 3, 'fissa'),
      ('spesa.casa.utenze', 'spesa.casa', 2, 'variabile_ricorrente'),
      ('spesa.casa.utenze.luce', 'spesa.casa.utenze', 3, 'variabile_ricorrente'),
      ('spesa.casa.manutenzione', 'spesa.casa', 2, 'variabile'),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, natura) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          'spesa',
          chiave,
          chiave,
          natura,
        ],
      );
    }
    Future<String> uscita(DateTime data, int cent, String chiave) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: data,
      descrizione: chiave,
      categoryId: idCategoria(chiave),
    );
    final luce = [
      await uscita(DateTime(2026, 9, 20), 5000, 'spesa.casa.utenze.luce'),
      await uscita(DateTime(2026, 10, 20), 6000, 'spesa.casa.utenze.luce'),
      await uscita(DateTime(2026, 11, 20), 7000, 'spesa.casa.utenze.luce'),
    ];
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'bolletta',
      nome: 'Luce',
      importoCent: -4000,
      importoStimato: true,
      frequenza: const Frequenza(UnitaFrequenza.mese, giorno: 20),
      inizio: DateTime(2026, 9, 20),
      accountId: conto,
      categoryId: idCategoria('spesa.casa.utenze.luce'),
      movimentiDaCollegare: luce,
    );
    await uscita(DateTime(2026, 12, 1), 70000, 'spesa.casa.abitazione.affitto');
    await uscita(DateTime(2026, 12, 6), 5000, 'spesa.casa.manutenzione');

    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 10));
    await piani.impostaLimite(spaceId: personale, categoryId: idCategoria('spesa.casa'), importoCent: 100000);
    final casa = (await piani.budgetDelMese(personale)).righe.single.andamento;
    expect(casa.spesoCent, 75000);
    // 700 € fissi + 50 € variabili proiettati sui 21 giorni che restano (+105 €)
    // + la luce del 20 stimata come la media degli ultimi 3 pagamenti (60 €)
    expect(casa.previstoCent, 75000 + 10500 + 6000);
    expect(casa.stato, StatoBudget.ok);
  });

  test('budget con riporto: avanzi e sforamenti dei mesi passati si sommano al limite', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final svago = idCategoria('spesa.svago_prova');
    await db.execute(
      'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) '
      "VALUES (?, NULL, 1, 'spesa', 'Svago', 'spesa.svago_prova')",
      [svago],
    );
    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 10));
    await piani.impostaLimite(spaceId: personale, categoryId: svago, importoCent: 10000, riporto: true);
    // il limite e' nato a ottobre (la data arriva dal server)
    await db.execute("UPDATE budget_lines SET created_at = '2026-10-03T08:00:00Z'");
    for (final (data, importo) in [
      (DateTime(2026, 10, 5), 6000),
      (DateTime(2026, 11, 7), 12000),
      (DateTime(2026, 12, 2), 3000),
    ]) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: importo,
        data: data,
        descrizione: 'Cinema',
        categoryId: svago,
      );
    }
    final riga = (await piani.budgetDelMese(personale)).righe.single;
    // ottobre +40, novembre -20: restano 20 euro in piu' a dicembre
    expect(riga.riporto, isTrue);
    expect(riga.riportoCent, 2000);
    expect(riga.limiteBaseCent, 10000);
    expect((riga.andamento.limiteCent, riga.andamento.spesoCent), (12000, 3000));

    // senza riporto conta solo il limite del mese
    await piani.impostaLimite(spaceId: personale, categoryId: svago, importoCent: 10000, riporto: false);
    final senza = (await piani.budgetDelMese(personale)).righe.single;
    expect((senza.riporto, senza.riportoCent, senza.andamento.limiteCent), (false, 0, 10000));
    // cambiare solo l'importo lascia la scelta com'era
    await piani.impostaLimite(spaceId: personale, categoryId: svago, importoCent: 9000);
    expect((await piani.budgetDelMese(personale)).righe.single.riporto, isFalse);
  });

  test('obiettivi: versamenti per persona, prelievi, conto collegato', () async {
    final personale = await spazioPersonale();
    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 8));
    final id = await piani.salvaObiettivo(
      spaceId: personale,
      nome: ' Viaggio ',
      importoCent: 120000,
      scadenza: DateTime(2027, 5, 31),
    );
    await piani.versa(goalId: id, spaceId: personale, importoCent: 30000);
    await piani.versa(goalId: id, spaceId: personale, importoCent: -5000);
    var o = (await piani.elencoObiettivi()).single;
    expect(o.nome, 'Viaggio');
    expect(o.andamento.versatoCent, 25000);
    expect(o.perPersona, {'Tu': 25000});
    expect(o.andamento.mesiRimasti, 6);
    expect(o.andamento.alMeseCent, 15834);

    final conto = await archivio.creaConto(spaceId: personale, nome: 'Salvadanaio', tipo: 'risparmio');
    await db.execute('UPDATE accounts SET saldo_iniziale_cent = 40000 WHERE id = ?', [conto]);
    await piani.salvaObiettivo(
      id: id,
      spaceId: personale,
      nome: 'Viaggio',
      importoCent: 120000,
      scadenza: DateTime(2027, 5, 31),
      accountId: conto,
    );
    o = (await piani.elencoObiettivi()).single;
    expect(o.conto, 'Salvadanaio');
    expect(o.andamento.versatoCent, 40000);
    expect(o.perPersona, isEmpty);

    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori['goal_contributions'], hasLength(2));
    expect(scrittore.valori['goal_contributions']!.first['user_id'], utente);

    await piani.eliminaObiettivo(id);
    expect(await piani.elencoObiettivi(), isEmpty);
  });
  test('cambi BCE: scaricati una volta, salvati, riusati per sei ore, offline quelli vecchi', () async {
    const xml90 =
        '<Cube><Cube time="2026-12-09"><Cube currency="USD" rate="1.0790"/></Cube>'
        '<Cube time="2026-12-08"><Cube currency="USD" rate="1.0700"/><Cube currency="GBP" rate="0.84"/></Cube></Cube>';
    const xmlOggi = '<Cube><Cube time="2026-12-10"><Cube currency="USD" rate="1.0812"/></Cube></Cube>';
    final richieste = <String>[];
    var adesso = DateTime(2026, 12, 10, 17);
    String? risposta = xml90;
    final cambi = ArchivioCambi(
      archivio,
      oggi: () => adesso,
      scarica: (url) async {
        richieste.add(url.path.split('/').last);
        return risposta;
      },
    );
    // la prima volta scarica i 90 giorni e li salva
    final t = (await cambi.tabella())!;
    expect(richieste, ['eurofxref-hist-90d.xml']);
    expect(t.giorni, 2);
    expect(t.tasso('USD', data: adesso), 1.079);
    expect((await cambi.quotazione('GBP'))!, (0.84, DateTime(2026, 12, 8)));
    expect((await cambi.salvata())!.giorni, 2);
    // entro sei ore non chiede nulla, anche da un archivio nuovo
    expect(
      (await ArchivioCambi(
        archivio,
        oggi: () => adesso,
        scarica: (_) async => fail('non deve scaricare'),
      ).tabella())!.giorni,
      2,
    );
    expect(richieste, hasLength(1));
    // dopo sei ore scarica solo il file di oggi e lo unisce
    adesso = DateTime(2026, 12, 11, 9);
    risposta = xmlOggi;
    final t2 = (await cambi.tabella())!;
    expect(richieste, ['eurofxref-hist-90d.xml', 'eurofxref-daily.xml']);
    expect(t2.giorni, 3);
    expect(t2.tasso('USD', data: adesso), 1.0812);
    expect(t2.tasso('GBP', data: adesso), 0.84); // la sterlina resta dall'ultimo giorno che l'aveva
    // offline: restano quelli salvati, e non si riprova per dieci minuti
    adesso = DateTime(2026, 12, 12, 9);
    risposta = null;
    expect((await cambi.tabella())!.giorni, 3);
    expect(richieste, hasLength(3));
    expect((await cambi.tabella())!.giorni, 3);
    expect(richieste, hasLength(3));
    adesso = DateTime(2026, 12, 12, 9, 11);
    risposta = 'non e\' xml';
    expect((await cambi.tabella())!.giorni, 3); // file rotto: si tengono i vecchi
    expect(richieste, hasLength(4));
    expect(descriviCambio(1.0812, DateTime(2026, 12, 10), 'USD'), '1 € = 1,0812 USD (BCE 10/12)');
    expect(testoCambio(168.45), '168,45');
  });
  test('stagionalita: mesi cari dagli anni passati, consiglio del mese e previsione corretta', () async {
    final spazio = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: spazio,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2024, 12, 1),
    );
    for (final (chiave, parent, livello) in [
      ('spesa.casa', null, 1),
      ('spesa.casa.utenze', 'spesa.casa', 2),
      ('spesa.svago', null, 1),
      ('spesa.svago.regali', 'spesa.svago', 2),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          'spesa',
          chiave.split('.').last,
          chiave,
        ],
      );
    }
    var n = 0;
    Future<void> movimento(String data, int cent, String? categoria, {String tipo = 'uscita'}) async {
      final id = 'stag${n++}';
      await db.execute(
        'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, descrizione) '
        "VALUES (?, ?, ?, ?, 'registrato', ?, ?, 'prova')",
        [id, spazio, conto, tipo, data, cent],
      );
      await db.execute(
        'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) '
        'VALUES (?, ?, ?, ?, ?)',
        ['s$id', spazio, id, categoria == null ? null : idCategoria(categoria), cent],
      );
    }

    // due anni interi, da dicembre 2024 a novembre 2026: 1.000 € al mese, a dicembre 500 € di regali in piu'
    for (var i = 0; i < 24; i++) {
      final m = DateTime(2024, 12 + i);
      final mese = '${m.year}-${m.month.toString().padLeft(2, '0')}';
      await movimento('$mese-02', 200000, null, tipo: 'entrata');
      await movimento('$mese-05', -100000, 'spesa.casa.utenze');
      if (m.month == 12) await movimento('$mese-20', -50000, 'spesa.svago.regali');
    }
    await movimento('2026-12-03', -3000, 'spesa.svago.regali'); // mese in corso: non conta

    final stagionalita = ArchivioStagionalita(archivio, oggi: () => DateTime(2026, 12, 8));
    final s = (await stagionalita.calcola())!;
    expect(s.mesiOsservati, 24);
    expect(s.mediaMensileCent, 104167);
    final dicembre = s.perMese(12);
    expect(dicembre.mediaCent, 150000);
    expect(dicembre.caro, isTrue);
    expect(dicembre.categorie.map((c) => c.id), [idCategoria('spesa.svago.regali')]);
    expect(s.perMese(5).caro, isFalse);
    expect(s.cari.map((m) => m.mese), [12]);
    expect((await stagionalita.nomiCategorie())[idCategoria('spesa.svago.regali')], 'svago › regali');
    // solo i conti di coppia: nessun movimento, niente stagionalita'
    expect(await stagionalita.calcola(tipoSpazio: 'condiviso'), isNull);

    // il consiglio del mese caro, con la categoria che lo spiega
    final consigli = ArchivioConsigli(archivio, oggi: () => DateTime(2026, 12, 8));
    final dati = await consigli.leggiDati();
    expect(dati.stagionalita?.perMese(12).extraCent, 45833);
    final avviso = (await consigli.calcola()).firstWhere((c) => c.tipo == 'stagionalita');
    expect(avviso.chiave, 'stagionalita:2026-12');
    expect(avviso.titolo, 'Questo mese di solito spendi 458,33 € in più');
    expect(avviso.testo, contains('in media 1.500,00 €, contro 1.041,67 € di un mese normale'));
    expect(avviso.testo, contains('soprattutto svago › regali (+458,33 €)'));
    expect(avviso.importoCent, 45833);
    // dal 15 novembre si avvisa del dicembre in arrivo
    final prima = (await ArchivioConsigli(
      archivio,
      oggi: () => DateTime(2026, 11, 20),
    ).calcola()).where((c) => c.tipo == 'stagionalita').toList();
    expect(prima.map((c) => c.chiave), ['stagionalita:2026-12']);
    expect(prima.single.titolo, 'A dicembre di solito spendi 456,52 € in più'); // senza novembre: 23 mesi
    expect(
      (await ArchivioConsigli(
        archivio,
        oggi: () => DateTime(2026, 11, 10),
      ).calcola()).where((c) => c.tipo == 'stagionalita'),
      isEmpty,
    );

    // la previsione di dicembre alza la media recente (settembre-novembre normali)
    final previsione = (await ArchivioPrevisione(
      archivio,
      orologio: () => DateTime(2026, 12, 8, 10),
    ).calcola()).first.previsione;
    expect(previsione.spesaGiornalieraCent, isNotNull);
    expect(previsione.fattoreStagionale, closeTo(1.5, 0.05));
    expect(previsione.conStagione, isTrue);
    expect(
      previsione.spesaGiornalieraStagionaleCent,
      (previsione.spesaGiornalieraCent! * previsione.fattoreStagionale).round(),
    );
  });
  test('consigli: dati dal database, spese essenziali e detraibili, nascondere', () async {
    final spazio = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: spazio,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 1, 1),
    );
    for (final (chiave, parent, livello, necessita, rif) in [
      ('spesa.casa', null, 1, null, null),
      ('spesa.casa.utenze', 'spesa.casa', 2, 'essenziale', null),
      ('spesa.casa.utenze.luce', 'spesa.casa.utenze', 3, 'essenziale', null),
      ('spesa.salute', null, 1, null, null),
      ('spesa.salute.farmacia', 'spesa.salute', 2, 'essenziale', null),
      ('spesa.salute.farmacia.farmaci', 'spesa.salute.farmacia', 3, 'essenziale', 'Spese sanitarie'),
      ('spesa.svago', null, 1, null, null),
      ('spesa.svago.uscite', 'spesa.svago', 2, 'discrezionale', null),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, necessita, rif_730) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          'spesa',
          chiave.split('.').last,
          chiave,
          necessita,
          rif,
        ],
      );
    }
    var n = 0;
    Future<void> movimento(String data, int cent, String? categoria, {String tipo = 'uscita'}) async {
      final id = 'mov${n++}';
      await db.execute(
        'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, descrizione) '
        "VALUES (?, ?, ?, ?, 'registrato', ?, ?, 'prova')",
        [id, spazio, conto, tipo, data, cent],
      );
      await db.execute(
        'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) '
        'VALUES (?, ?, ?, ?, ?)',
        ['s$id', spazio, id, categoria == null ? null : idCategoria(categoria), cent],
      );
    }

    for (final m in ['09', '10', '11']) {
      await movimento('2026-$m-01', 200000, null, tipo: 'entrata');
      await movimento('2026-$m-05', -8000, 'spesa.casa.utenze.luce');
      await movimento('2026-$m-10', -2000, 'spesa.salute.farmacia.farmaci');
      await movimento('2026-$m-20', m == '11' ? -30000 : -10000, 'spesa.svago.uscite');
    }
    await movimento('2026-12-03', -5000, 'spesa.svago.uscite'); // mese in corso: non conta

    final consigli = ArchivioConsigli(archivio, oggi: () => DateTime(2026, 12, 8));
    final dati = await consigli.leggiDati();
    expect(dati.mesi.map((m) => m.mese.month), [6, 7, 8, 9, 10, 11]);
    final novembre = dati.mesi.last;
    expect(novembre.entrateCent, 200000);
    expect(novembre.usciteCent, 40000);
    expect(novembre.essenzialiCent, 10000);
    expect(novembre.perCategoria[idCategoria('spesa.svago.uscite')], 30000);
    expect(novembre.perCategoria[idCategoria('spesa.casa.utenze')], 8000);
    expect(dati.nomiCategorie[idCategoria('spesa.svago.uscite')], 'svago › uscite');
    expect(dati.annoDetraibili, 2026);
    expect(dati.detraibili, {'Spese sanitarie': 6000});
    // saldo 1.000 + 3 x 2.000 - 3 x 200 - 100 (ottobre e settembre) ... come nella lista conti
    final saldo = (await archivio.conti().first).single.saldoCent;
    expect(dati.saldoCorrentiCent, saldo);

    var elenco = await consigli.calcola();
    final crescita = elenco.firstWhere((c) => c.tipo == 'categoria_in_crescita');
    expect(crescita.titolo, 'svago › uscite: +200% a novembre 2026');
    expect(elenco.map((c) => c.tipo), contains('spese_730'));

    await consigli.nascondi(crescita);
    elenco = await consigli.calcola();
    expect(elenco.where((c) => c.tipo == 'categoria_in_crescita'), isEmpty);
    expect(await consigli.contaNascosti(), 1);
    final riga = await db.get('SELECT tipo, periodo, stato, dati FROM insights');
    expect(riga['periodo'], '2026-11-01');
    expect(valoriPerServer('insights', {'dati': riga['dati']})['dati'], isA<Map<String, dynamic>>());

    await consigli.ripristina(crescita);
    expect((await consigli.calcola()).where((c) => c.tipo == 'categoria_in_crescita'), hasLength(1));
    await consigli.nascondi(crescita);
    await consigli.ripristinaNascosti();
    expect(await consigli.contaNascosti(), 0);
  });
  test(
    'promemoria: preavviso salvato, avvisi su Windows senza ripetizioni, programmati su Android',
    () async {
      expect(leggiPreavviso('[7,1]'), [7, 1]);
      expect(leggiPreavviso('{3,0}'), [3, 0]);
      expect(leggiPreavviso(null), preavvisoPredefinito);
      expect(leggiPreavviso('[]'), isEmpty);

      final spazio = await spazioPersonale();
      final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut', tipo: 'corrente');
      final (id, _) = await archivio.scadenze.salva(
        spaceId: spazio,
        tipo: 'bolletta',
        nome: 'Luce',
        importoCent: -6000,
        importoStimato: true,
        frequenza: const Frequenza(UnitaFrequenza.mese, giorno: 10),
        inizio: DateTime(2026, 1, 10),
        accountId: conto,
        giorniPreavviso: [1, 7, 1],
      );
      final riga = await db.get('SELECT giorni_preavviso FROM recurrences WHERE id = ?', [id]);
      expect(riga['giorni_preavviso'], '[7,1]');
      expect(
        valoriPerServer('recurrences', {'giorni_preavviso': riga['giorni_preavviso']})['giorni_preavviso'],
        [7, 1],
      );
      expect((await archivio.scadenze.scadenze().first).single.giorniPreavviso, [7, 1]);

      // Windows: il 9 dicembre alle 10 l'avviso di "domani" (ore 9) è da mostrare
      var adesso = DateTime(2026, 12, 9, 10);
      final windows = CanaleFinto(programmabile: false);
      final gestore = GestorePromemoria(archivio, windows, adesso: () => adesso);
      await gestore.aggiorna();
      expect(windows.mostrate, ['Scade domani: Luce | 60,00 € da pagare il 10 dicembre']);
      await gestore.aggiorna();
      expect(windows.mostrate, hasLength(1)); // non si ripete
      adesso = DateTime(2026, 12, 9, 8); // prima dell'ora: niente di nuovo
      await gestore.aggiorna();
      expect(windows.mostrate, hasLength(1));

      // Android: gli avvisi futuri vanno al sistema, nessuno mostrato dall'app
      adesso = DateTime(2026, 12, 11, 12);
      final android = CanaleFinto(programmabile: true);
      final gestoreAndroid = GestorePromemoria(archivio, android, adesso: () => adesso);
      await gestoreAndroid.aggiorna();
      expect(android.mostrate, isEmpty);
      expect(android.programmate.map((p) => p.quando).take(2), [
        DateTime(2027, 1, 3, 9),
        DateTime(2027, 1, 9, 9),
      ]);

      // spenti: niente programmato
      await archivio.promemoria.impostaAttivi(false);
      expect(await archivio.promemoria.attivi(), isFalse);
      await gestoreAndroid.aggiorna();
      expect(android.programmate, isEmpty);
      await archivio.promemoria.impostaAttivi(true);
      await archivio.promemoria.impostaOra(20);
      await gestoreAndroid.aggiorna();
      expect(android.programmate.first.quando, DateTime(2027, 1, 3, 20));
    },
  );

  test('banca: movimenti nuovi, saldo allineato, giroconti col cointestato, niente doppioni', () async {
    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut personale',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    var adesso = DateTime(2026, 12, 8, 10);
    final ponte = PonteFinto(orologio: () => adesso)
      ..transazioni = [
        transazione(
          ref: 't1',
          importo: '12.50',
          data: '2026-12-05',
          controparte: 'Esselunga',
          info: 'Esselunga',
        ),
        transazione(
          ref: 't2',
          importo: '1500.00',
          data: '2026-12-01',
          uscita: false,
          controparte: 'AZIENDA ESEMPIO SPA',
        ),
        transazione(
          ref: 't3',
          importo: '500.00',
          data: '2026-12-02',
          controparte: 'MARIO ROSSI & ANNA BIANCHI',
        ),
        transazione(ref: 't4', importo: '3.00', data: '2026-12-08', stato: 'PDNG', controparte: 'Bar'),
      ]
      ..saldi = [
        {
          'balance_type': 'CLBD',
          'balance_amount': {'amount': '2000.00', 'currency': 'EUR'},
        },
      ];
    final c = (await ponte.collega(accountId: mio, banca: 'Revolut')).id;
    ponte.consenso(c);
    final banca = SincronizzatoreBanca(archivio, ponte, orologio: () => adesso);

    final primo = await banca.aggiornaTutti();
    expect(primo, hasLength(1));
    expect(primo.single.errore, isNull);
    final salvati = primo.single.salvataggio!;
    expect((salvati.importati, salvati.inAttesa, salvati.saldiImpostati), (3, 1, 1));
    // conto vuoto: si leggono gli ultimi 89 giorni
    expect(ponte.richiesteDal.single, DateTime(2026, 9, 10));
    // saldo dell'app = saldo contabile della banca meno il caffe' in attesa, gia' scalato come su Revolut
    expect((await archivio.conti().first).single.saldoCent, 199700);
    expect(primo.single.saldo!.corrisponde, isTrue);
    final movimenti = await archivio.movimenti().first;
    expect(movimenti.firstWhere((m) => m.importoCent == -50000).tipo, 'giroconto');
    expect(movimenti.firstWhere((m) => m.importoCent == 150000).tipo, 'entrata');
    final lotto = await db.get('SELECT formato, nome_file FROM import_batches');
    expect((lotto['formato'], lotto['nome_file']), ('psd2', 'Collegamento Revolut'));
    expect(banca.collegamenti.value!.single.ultimoAggiornamento, adesso);
    // il movimento non ancora contabilizzato e' un movimento vero, segnato "in attesa"
    expect(movimenti.where((m) => m.inAttesa).map((m) => (m.descrizione, m.importoCent, m.conto)), [
      ('Bar', -300, 'Revolut personale'),
    ]);

    // riaprendo l'app subito dopo non si richiama la banca
    expect(await banca.aggiornaTutti(), isEmpty);
    expect(ponte.richiesteDal, hasLength(1));

    // piu' tardi: si rilegge da 10 giorni prima dell'ultimo aggiornamento, senza doppioni
    adesso = DateTime(2026, 12, 8, 16);
    ponte.transazioni = [
      ...ponte.transazioni,
      transazione(ref: 't5', importo: '40.00', data: '2026-12-08', controparte: 'Farmacia'),
    ];
    ponte.transazioni.removeWhere((t) => t['status'] == 'PDNG');
    // la banca ha registrato la farmacia: anche il suo saldo scende di 40
    ponte.saldi = [
      {
        'balance_type': 'CLBD',
        'balance_amount': {'amount': '1960.00', 'currency': 'EUR'},
      },
    ];
    final secondo = await banca.aggiornaTutti();
    expect(
      (await archivio.movimenti().first).where((m) => m.inAttesa),
      isEmpty,
      reason: 'il caffe\' in attesa e\' sparito senza essere contabilizzato: tolto',
    );
    expect(ponte.richiesteDal.last, DateTime(2026, 11, 28));
    final s2 = secondo.single.salvataggio!;
    expect((s2.importati, s2.saldiImpostati, s2.rientrati, s2.giaPresenti), (1, 0, 1, 3));
    expect((await archivio.conti().first).single.saldoCent, 196000);

    // consenso scaduto: l'errore arriva all'utente, i dati restano
    ponte.errore = const ErroreBanca('Il consenso della banca è scaduto', stato: 409);
    final scaduto = await banca.aggiornaTutti(forza: true);
    expect(scaduto.single.errore!.daRicollegare, isTrue);
    expect(banca.esiti.value[c]!.errore, isNotNull);
    expect(await archivio.movimenti().first, hasLength(4));
  });

  test('aggiornamenti: propone la versione nuova, al massimo ogni 6 ore, e rispetta "Più tardi"', () async {
    var adesso = DateTime(2026, 12, 8, 10);
    final fonte = FonteFinta(12);
    ControlloAggiornamenti controllo(int versione) =>
        ControlloAggiornamenti(db, fonte, versione: versione, orologio: () => adesso);

    // build senza numero: non controlla
    final sviluppo = controllo(0);
    expect(await sviluppo.daProporre(forza: true), isNull);
    expect(fonte.letture, 0);

    // stessa versione: niente
    expect(await controllo(12).daProporre(), isNull);

    final c = controllo(10);
    expect((await c.daProporre())!.numero, 12);
    // subito dopo non si richiede
    expect(await c.daProporre(), isNull);
    expect(fonte.letture, 2);

    // "Più tardi": per 24 ore la stessa versione non si ripropone
    await c.rimanda((await c.daProporre(forza: true))!);
    adesso = adesso.add(const Duration(hours: 7));
    expect(await c.daProporre(), isNull);
    // a mano si vede comunque
    expect((await c.daProporre(forza: true))!.numero, 12);
    // una versione ancora piu' nuova si propone subito
    fonte.numero = 13;
    adesso = adesso.add(const Duration(hours: 7));
    expect((await c.daProporre())!.numero, 13);

    // senza rete: si riprova alla prossima apertura, senza aspettare 6 ore
    final d = controllo(10);
    fonte.numero = null;
    expect(await d.daProporre(), isNull);
    expect(d.raggiungibile, isFalse);
    fonte.numero = 13;
    expect((await d.daProporre())!.numero, 13);
    // dopo 24 ore "Più tardi" scade
    await d.rimanda((await d.daProporre(forza: true))!);
    adesso = adesso.add(const Duration(hours: 25));
    expect((await d.daProporre())!.numero, 13);
  });

  test(
    'banca: le voci in attesa scalano subito come su Revolut, poi diventano definitive o rientrano',
    () async {
      final personale = await spazioPersonale();
      final conto = await archivio.creaConto(
        spaceId: personale,
        nome: 'Cointestato',
        tipo: 'corrente',
        istituto: 'Revolut',
      );
      var adesso = DateTime(2026, 12, 11, 10);
      // la banca da' solo il disponibile (ITAV): 200, con un pagamento da 131 ancora in attesa gia' tolto
      Map<String, dynamic> disponibile(String importo) => {
        'balance_type': 'ITAV',
        'balance_amount': {'amount': importo, 'currency': 'EUR'},
      };
      final stipendio = transazione(
        ref: 'a1',
        importo: '1500.00',
        data: '2026-12-01',
        uscita: false,
        controparte: 'DITTA ESEMPIO',
      );
      final ponte = PonteFinto(orologio: () => adesso)
        ..transazioni = [
          stipendio,
          transazione(
            ref: 'a2',
            importo: '131.00',
            data: '2026-12-11',
            stato: 'PDNG',
            controparte: 'Negozio online',
          ),
        ]
        ..saldi = [disponibile('200.00')];
      final c = (await ponte.collega(accountId: conto, banca: 'Revolut')).id;
      ponte.consenso(c);
      final banca = SincronizzatoreBanca(archivio, ponte, orologio: () => adesso);
      Future<int> saldo() async => (await archivio.conti().first).single.saldoCent;
      Future<List<VoceMovimento>> elenco() => archivio.movimenti().first;
      Future<Iterable<VoceMovimento>> correzioni() async =>
          (await elenco()).where((m) => m.descrizione == descrizioneAllineamentoBanca);

      final primo = (await banca.aggiornaTutti()).single;
      expect(primo.errore, isNull);
      expect((primo.salvataggio!.importati, primo.salvataggio!.inAttesa), (1, 1));
      // come sulla carta: il pagamento in attesa e' gia' scalato
      expect(await saldo(), 20000);
      final negozio = (await elenco()).singleWhere((m) => m.inAttesa);
      expect(
        (negozio.descrizione, negozio.importoCent, negozio.data),
        ('Negozio online', -13100, DateTime(2026, 12, 11)),
      );
      final s = primo.saldo!;
      expect(
        (s.saldoCent, s.tipo, s.inAttesaCent, s.attesoCent, s.appCent, s.allineatoCent),
        (20000, 'ITAV', -13100, 20000, 20000, null),
      );
      expect(s.corrisponde, isTrue);
      expect(await archivio.consigli.saldiBancaDiversi(), isEmpty);
      // la categoria data mentre e' in attesa resta quando diventa definitivo
      final casa = idCategoria('spesa.casa.arredamento');
      await archivio.assegnaCategoria(negozio, casa);
      // rileggendo subito non si crea un doppione
      final ripetuto = (await banca.aggiornaTutti(forza: true)).single.salvataggio!;
      expect((ripetuto.importati, ripetuto.inAttesa, ripetuto.giaPresenti), (0, 0, 1));
      expect(await saldo(), 20000);

      // la banca contabilizza il pagamento: stesso movimento, non piu' in attesa, saldo invariato
      adesso = DateTime(2026, 12, 12, 10);
      ponte.transazioni = [
        stipendio,
        transazione(ref: 'a2', importo: '131.00', data: '2026-12-12', controparte: 'Negozio online'),
      ];
      final secondo = (await banca.aggiornaTutti()).single;
      expect((secondo.salvataggio!.importati, secondo.salvataggio!.confermati), (0, 1));
      expect(await saldo(), 20000);
      final confermato = (await elenco()).singleWhere((m) => m.descrizione == 'Negozio online');
      expect(
        (confermato.id, confermato.inAttesa, confermato.data, confermato.categoryId),
        (negozio.id, false, DateTime(2026, 12, 12), casa),
      );
      expect(secondo.saldo!.allineatoCent, isNull);
      expect(await correzioni(), isEmpty);

      // un pagamento va in attesa: scende subito...
      adesso = DateTime(2026, 12, 13, 10);
      ponte.transazioni = [
        ...ponte.transazioni,
        transazione(ref: 'a3', importo: '20.00', data: '2026-12-13', stato: 'PDNG', controparte: 'Bar'),
      ];
      ponte.saldi = [disponibile('180.00')];
      await banca.aggiornaTutti(forza: true);
      expect(await saldo(), 18000);
      // ... e non va a buon fine: sparisce e i soldi rientrano
      adesso = DateTime(2026, 12, 14, 10);
      ponte.transazioni.removeWhere((t) => t['entry_reference'] == 'a3');
      ponte.saldi = [disponibile('200.00')];
      final rientro = (await banca.aggiornaTutti(forza: true)).single;
      expect(rientro.salvataggio!.rientrati, 1);
      expect(await saldo(), 20000);
      expect((await elenco()).where((m) => m.descrizione == 'Bar'), isEmpty);
      expect(await correzioni(), isEmpty);

      // la banca contabilizza con un altro riferimento e un importo un po' diverso (cambio valuta)
      adesso = DateTime(2026, 12, 15, 10);
      ponte.transazioni = [
        ...ponte.transazioni,
        transazione(
          ref: 'h-attesa',
          importo: '50.00',
          data: '2026-12-15',
          stato: 'PDNG',
          controparte: 'Hotel',
        ),
      ];
      ponte.saldi = [disponibile('150.00')];
      await banca.aggiornaTutti(forza: true);
      final hotel = (await elenco()).singleWhere((m) => m.inAttesa);
      expect(await saldo(), 15000);
      adesso = DateTime(2026, 12, 17, 10);
      ponte.transazioni = [
        ...ponte.transazioni.where((t) => t['entry_reference'] != 'h-attesa'),
        transazione(ref: 'h-fine', importo: '52.00', data: '2026-12-17', controparte: 'Hotel'),
      ];
      ponte.saldi = [disponibile('148.00')];
      final cambio = (await banca.aggiornaTutti(forza: true)).single.salvataggio!;
      expect((cambio.importati, cambio.confermati, cambio.rientrati), (0, 1, 0));
      final hotelFinale = (await elenco()).singleWhere((m) => m.descrizione == 'Hotel');
      expect((hotelFinale.id, hotelFinale.importoCent, hotelFinale.inAttesa), (hotel.id, -5200, false));
      expect(await saldo(), 14800);
      expect(await correzioni(), isEmpty);

      // un saldo che non torna: l'app si allinea da sola con una correzione visibile
      adesso = DateTime(2026, 12, 18, 10);
      ponte.saldi = [disponibile('160.00')];
      final terzo = (await banca.aggiornaTutti(forza: true)).single;
      expect(terzo.saldo!.allineatoCent, 1200);
      expect(await saldo(), 16000);
      final correzione = (await correzioni()).single;
      expect(
        (correzione.importoCent, correzione.tipo, correzione.data),
        (1200, 'giroconto', DateTime(2026, 12, 18)),
      );

      // un movimento a mano dopo la lettura: la differenza si segnala e si allinea con un tocco
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 1000,
        data: adesso,
        descrizione: 'Spesa a mano',
      );
      expect(await saldo(), 15000);
      final consiglio = (await archivio.consigli.saldiBancaDiversi()).single;
      expect(consiglio.azione, AzioneConsiglio.apriBanca);
      expect(consiglio.titolo, 'Il saldo di Cointestato non corrisponde alla banca');
      expect(consiglio.testo, contains('mancano 10,00 €'));
      expect((await archivio.consigli.calcola()).first.tipo, 'saldo_banca');
      expect(await archivio.saldiBanca.allinea(conto, oggi: adesso), 1000);
      expect(await saldo(), 16000);
      expect((await archivio.saldiBanca.di(conto))!.corrisponde, isTrue);
      expect(await archivio.consigli.saldiBancaDiversi(), isEmpty);
      expect(await archivio.saldiBanca.allinea(conto, oggi: adesso), isNull);

      // scollegando, le voci in attesa restano come movimenti normali e la lettura si dimentica
      ponte.transazioni = [
        ...ponte.transazioni,
        transazione(ref: 'a9', importo: '5.00', data: '2026-12-18', stato: 'PDNG', controparte: 'Edicola'),
      ];
      ponte.saldi = [disponibile('155.00')];
      await banca.aggiornaTutti(forza: true);
      expect((await elenco()).where((m) => m.inAttesa), hasLength(1));
      await archivio.confermaInAttesa(conto);
      await archivio.saldiBanca.dimentica(conto);
      expect((await elenco()).where((m) => m.inAttesa), isEmpty);
      expect(await saldo(), 15500);
      expect(await archivio.saldiBanca.elenco(), isEmpty);
    },
  );

  test('banca: sostituisce l\'estratto conto e passa categorie, etichette e scontrini', () async {
    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut personale',
      tipo: 'corrente',
      istituto: 'Revolut',
    );
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );
    final daEstratto = await archivio.movimenti().first;
    expect(daEstratto, hasLength(12));

    // ritocchi fatti a mano sui movimenti dell'estratto
    final google = daEstratto.firstWhere((m) => m.importoCent == -799);
    const categoriaScelta = 'cccccccc-0000-0000-0000-000000000001';
    await db.execute('UPDATE transaction_splits SET category_id = ? WHERE transaction_id = ?', [
      categoriaScelta,
      google.id,
    ]);
    await db.execute(
      "INSERT INTO attachments (id, space_id, transaction_id, percorso, mime) VALUES ('allegato-1', ?, ?, 'x.jpg', 'image/jpeg')",
      [personale, google.id],
    );
    final pizzeria = daEstratto.firstWhere((m) => m.importoCent == -1850);
    await archivio.etichette.aggiungi(
      transactionId: pizzeria.id,
      etichetta: await archivio.etichette.trovaOCrea(personale, 'cena'),
    );

    // la banca da' gli ultimi 89 giorni: dall'8 novembre
    final adesso = DateTime(2027, 2, 5, 10);
    final ponte = PonteFinto(orologio: () => adesso)
      ..transazioni = [
        transazione(ref: 'g', importo: '7.99', data: '2026-11-13', controparte: 'Google'),
        transazione(ref: 'r', importo: '7.99', data: '2026-11-18', uscita: false, controparte: 'Google Play'),
        transazione(ref: 'p1', importo: '18.50', data: '2026-11-23', controparte: 'Pizzeria Esempio'),
        transazione(ref: 'p2', importo: '18.50', data: '2026-11-23', controparte: 'Pizzeria Esempio'),
        transazione(ref: 'f', importo: '40.00', data: '2027-01-10', controparte: 'Farmacia'),
      ]
      ..saldi = [
        {
          'balance_type': 'CLBD',
          'balance_amount': {'amount': '150.00', 'currency': 'EUR'},
        },
      ];
    ponte.consenso((await ponte.collega(accountId: mio, banca: 'Revolut')).id);
    final banca = SincronizzatoreBanca(archivio, ponte, orologio: () => adesso);
    final c = (await banca.ricarica()).single;
    expect(banca.inizioStorico, DateTime(2026, 11, 8));
    expect(await archivio.movimentiDaEstratto(dal: banca.inizioStorico).first, {
      mio: (tutti: 12, recenti: 4),
    });

    // solo il periodo che la banca copre
    final primo = await banca.sostituisciEstratto(c, tutto: false);
    expect((primo.tolti, primo.abbinati, primo.salvataggio.importati), (4, 4, 5));
    expect(primo.saldoAllineato, isTrue);
    expect(await archivio.movimenti().first, hasLength(13));
    expect((await archivio.conti().first).single.saldoCent, 15000);
    expect(await archivio.movimentiDaEstratto(dal: banca.inizioStorico).first, {mio: (tutti: 8, recenti: 0)});
    final googleBanca = await db.get(
      "SELECT t.id FROM transactions t JOIN import_batches b ON b.id = t.import_batch_id "
      "WHERE b.formato = 'psd2' AND t.importo_cent = -799 AND t.deleted_at IS NULL",
    );
    final categoria = await db.get(
      'SELECT category_id FROM transaction_splits WHERE transaction_id = ? AND deleted_at IS NULL',
      [googleBanca['id']],
    );
    expect(categoria['category_id'], categoriaScelta);
    expect(
      (await db.get("SELECT transaction_id FROM attachments WHERE id = 'allegato-1'"))['transaction_id'],
      googleBanca['id'],
    );
    final conEtichetta = await db.getAll(
      'SELECT t.import_hash FROM transaction_tags x JOIN transactions t ON t.id = x.transaction_id '
      'WHERE t.deleted_at IS NULL',
    );
    expect(conEtichetta, hasLength(1));
    final pizzerieBanca = (await archivio.movimenti().first).where((m) => m.importoCent == -1850);
    expect(pizzerieBanca.map((m) => m.etichette.length).toList()..sort(), [0, 1]);
    // le righe dell'estratto tolte restano solo come cancellate
    expect(
      (await db.get('SELECT deleted_at FROM transactions WHERE id = ?', [google.id]))['deleted_at'],
      isNotNull,
    );

    // poi tutto l'estratto: restano solo i movimenti della banca
    final secondo = await banca.sostituisciEstratto((await banca.ricarica()).single, tutto: true);
    expect((secondo.tolti, secondo.abbinati, secondo.salvataggio.importati), (8, 0, 0));
    expect(secondo.salvataggio.giaPresenti, 5);
    expect(await archivio.movimenti().first, hasLength(5));
    expect((await archivio.conti().first).single.saldoCent, 15000);
    expect(
      (await db.get('SELECT data_saldo_iniziale FROM accounts WHERE id = ?', [mio]))['data_saldo_iniziale'],
      '2026-11-13',
    );
    expect(await archivio.movimentiDaEstratto(dal: banca.inizioStorico).first, isEmpty);
  });

  test('patrimonio: uguale alla somma dei conti, giorno per giorno dall\'estratto', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    await archivio.creaConto(
      spaceId: coppia,
      nome: 'Revolut cointestato',
      tipo: 'corrente',
      saldoInizialeCent: 30000,
      dataSaldoIniziale: DateTime(2026, 12, 1),
    );
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    final salvadanaio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Salvadanaio',
      tipo: 'salvadanaio',
    );
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio, ProdottoRevolut.risparmi: salvadanaio},
      nomeFile: 'estratto.csv',
    );
    final conti = await archivio.conti().first;
    final somma = conti.fold<int>(0, (t, c) => t + c.saldoCent);

    final a = await archivio.patrimonio.calcola(dal: DateTime(2026, 10, 1), al: DateTime(2026, 12, 8));
    expect(a.attuale, somma);
    expect(a.conti, hasLength(3));
    expect(a.perConto[mio]!.last, conti.firstWhere((c) => c.id == mio).saldoCent);
    // prima dell'estratto il conto personale non ha saldo; il cointestato parte il primo dicembre
    expect(a.perConto[mio]!.first, isNull);
    expect(a.condiviso.last, 30000);
    expect(a.personale.last, somma - 30000);
    // ogni giorno: coppia + personale = totale
    for (var i = 0; i < a.giorni.length; i++) {
      if (a.totale[i] == null) continue;
      expect(a.condiviso[i]! + a.personale[i]!, a.totale[i]);
    }

    // si aggiorna con i movimenti nuovi
    final aggiornato = archivio.patrimonio.andamento(dal: DateTime(2026, 12, 1), al: DateTime(2026, 12, 8));
    expect((await aggiornato.first).attuale, somma);
  });

  test('coppia: versamenti riconosciuti dal nome, voci, quote e pareggio', () async {
    const lei = '22222222-2222-2222-2222-222222222222';
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    // i membri arrivano dal server: qui li scriviamo a mano
    await db.execute(
      "INSERT INTO space_members (id, space_id, user_id, ruolo, created_at) VALUES "
      "('m1', ?, ?, 'owner', '2026-12-01'), ('m2', ?, ?, 'owner', '2026-12-02')",
      [coppia, utente, coppia, lei],
    );
    final comune = await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Personale', tipo: 'corrente');
    var n = 0;
    Future<String> mov(
      String conto,
      String spazio,
      String data,
      int cent,
      String tipo,
      String descrizione,
    ) async {
      final id = 't${n++}';
      await db.execute(
        "INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione) "
        "VALUES (?, ?, ?, ?, ?, ?, 'registrato', ?)",
        [id, spazio, conto, data, cent, tipo, descrizione],
      );
      return id;
    }

    await mov(comune, coppia, '2026-12-01', 100000, 'entrata', 'MARIO ROSSI');
    await mov(comune, coppia, '2026-12-01', 60000, 'entrata', 'ANNA BIANCHI');
    final ignota = await mov(comune, coppia, '2026-12-02', 5000, 'entrata', 'Contanti');
    await mov(comune, coppia, '2026-12-03', -8000, 'uscita', 'Esselunga');
    final cena = await mov(mio, personale, '2026-12-04', -4000, 'uscita', 'Ristorante');

    var dati = (await archivio.coppia.calcola())!;
    expect(dati.completa, isTrue);
    expect(dati.membri.map((m) => m.nome), ['Tu', 'Partner']);
    // senza nomi nei bonifici nessun versamento e' riconosciuto
    expect(dati.bilancio.contributi, isEmpty);
    expect(dati.bilancio.daAttribuire, hasLength(3));
    expect(dati.nomiBonifici, containsAll(['MARIO ROSSI', 'ANNA BIANCHI']));

    await archivio.coppia.impostaMembro(dati, dati.io!, nomeBanca: 'Mario Rossi');
    await archivio.coppia.impostaMembro(dati, dati.altro!, nomeBanca: 'ANNA BIANCHI');
    await archivio.coppia.attribuisci(ignota, lei);
    await archivio.coppia.aggiungiVoce(
      spaceId: coppia,
      tipo: 'spesa_condivisa',
      userId: utente,
      importoCent: -4000,
      data: DateTime(2026, 12, 4),
      descrizione: 'Ristorante',
      transactionId: cena,
    );
    dati = (await archivio.coppia.calcola())!;
    expect(dati.altro!.nome, 'Anna Bianchi');
    final b = dati.bilancio;
    expect(b.daAttribuire, isEmpty);
    expect((b.messoDa(utente), b.messoDa(lei)), (104000, 65000));
    final p = b.pareggio!;
    expect((p.da.id, p.a.id, p.importoCent), (lei, utente, 19500));
    expect((await archivio.coppia.voceDi(cena).first)!.tipo, 'spesa_condivisa');

    // quota 60/40: chi guadagna di piu' mette di piu'
    await archivio.coppia.impostaMembro(dati, dati.io!, quota: 60);
    final quote = await db.getAll('SELECT user_id, quota_default FROM space_members ORDER BY id');
    expect(quote.map((r) => r['quota_default']), [60, 40]);
    dati = (await archivio.coppia.calcola())!;
    expect(dati.bilancio.differenza(utente), 104000 - (169000 * 0.6).round());

    // pareggio registrato: si torna in pari
    final d = dati.bilancio.pareggio!;
    await archivio.coppia.aggiungiVoce(
      spaceId: coppia,
      tipo: 'pareggio',
      userId: d.da.id,
      versoUserId: d.a.id,
      importoCent: d.importoCent,
      data: DateTime(2026, 12, 8),
    );
    expect((await archivio.coppia.calcola())!.bilancio.pareggio, isNull);

    // le modifiche vanno al server con le colonne giuste
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori['split_entries'], hasLength(2));
    expect(scrittore.chiamate, contains('aggiorna space_members [nome_banca]'));
    expect(scrittore.chiamate, contains('aggiorna transactions [pagato_da]'));
  });

  test('previsione di fine mese: per spazio, scadenze, spese variabili', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final comune = await archivio.creaConto(
      spaceId: coppia,
      nome: 'Cointestato',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    await archivio.creaConto(
      spaceId: personale,
      nome: 'Personale',
      tipo: 'corrente',
      saldoInizialeCent: 30000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    // spese variabili nel cointestato: 90 euro dal 10 settembre (89 giorni) = circa 1 euro al giorno
    for (var i = 0; i < 9; i++) {
      await db.execute(
        "INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione) "
        "VALUES (?, ?, ?, ?, -1000, 'uscita', 'registrato', 'Spesa')",
        [
          'v$i',
          coppia,
          comune,
          '2026-${(9 + i ~/ 3).toString().padLeft(2, '0')}-${(10 + i).toString().padLeft(2, '0')}',
        ],
      );
    }
    await archivio.scadenze.salva(
      spaceId: coppia,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -70000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: comune,
    );
    final previsione = ArchivioPrevisione(archivio, orologio: () => DateTime(2026, 12, 8, 10));
    final elenco = await previsione.calcola();
    expect(elenco.map((p) => p.nome), ['Tutti i conti', 'Coppia', 'Personale']);
    final c = elenco[1].previsione;
    expect(c.saldoOggiCent, 91000);
    expect(c.voci.single.nome, 'Affitto');
    expect(c.spesaGiornalieraCent, -101);
    expect(c.saldoFinaleCent, 91000 - 70000 - 23 * 101);
    expect(elenco[2].previsione.saldoFinaleCent, 30000);
    expect(elenco[2].entrateFisse, isFalse);
    expect(elenco.first.previsione.saldoFinaleCent, c.saldoFinaleCent + 30000);
    // il grafico del mese: reale fino a oggi, previsto da oggi
    expect(elenco[1].realeMese[7], 91000);
    expect(elenco[1].realeMese[8], isNull);
    expect(elenco[1].previstoMese[6], isNull);
    expect(elenco[1].previstoMese.last, c.saldoFinaleCent);
  });

  test('sezioni: personale e coppia separano conti, movimenti, totali, patrimonio e previsione', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final comune = await archivio.creaConto(
      spaceId: coppia,
      nome: 'Cointestato',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 11, 1),
    );
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Personale',
      tipo: 'corrente',
      saldoInizialeCent: 20000,
      dataSaldoIniziale: DateTime(2026, 11, 1),
    );
    for (final (id, spazio, conto, importo, tipo) in [
      ('c1', coppia, comune, -5000, 'uscita'),
      ('p1', personale, mio, -1500, 'uscita'),
      ('p2', personale, mio, 200000, 'entrata'),
    ]) {
      await db.execute(
        'INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione) '
        "VALUES (?, ?, ?, '2026-11-10', ?, ?, 'registrato', ?)",
        [id, spazio, conto, importo, tipo, id],
      );
    }
    await inviaModifiche(db, ScrittoreFinto());
    final novembre = DateTime(2026, 11);
    Future<Set<String>> movimenti() async => {for (final m in await archivio.movimenti().first) m.id};

    // all'inizio si vede tutto
    expect(await archivio.sezione().first, Sezione.tutto);
    expect(await movimenti(), {'c1', 'p1', 'p2'});
    expect((await archivio.totaliMese(novembre).first).usciteCent, 6500);
    expect((await archivio.contiDellaSezione().first).map((c) => c.nome), ['Cointestato', 'Personale']);

    // solo i conti personali
    await archivio.scegliSezione(Sezione.personale);
    expect(await movimenti(), {'p1', 'p2'});
    final totali = await archivio.totaliMese(novembre).first;
    expect((totali.entrateCent, totali.usciteCent), (200000, 1500));
    expect(await archivio.spesePerCategoria(novembre).first, {null: 1500});
    final andamento = await archivio.andamento(oggi: DateTime(2026, 12, 8)).first;
    expect(andamento[10].$2.usciteCent, 1500);
    expect((await archivio.contiDellaSezione().first).map((c) => c.nome), ['Personale']);
    expect(await archivio.conti().first, hasLength(2), reason: 'gli altri elenchi restano completi');
    final patrimonio = await archivio.patrimonio
        .andamento(dal: DateTime(2026, 11, 1), al: DateTime(2026, 12, 8))
        .first;
    expect(patrimonio.attuale, 20000 - 1500 + 200000);
    expect((await archivio.previsione.osserva().first).map((p) => p.nome), ['Personale']);

    // solo il cointestato; uno stream gia' aperto passa alla sezione nuova
    final visti = <Set<String>>[];
    final ascolto = archivio.movimenti().listen((m) => visti.add({for (final x in m) x.id}));
    Future<void> finche(bool Function() condizione) async {
      for (var i = 0; i < 100 && !condizione(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(condizione(), isTrue);
    }

    await finche(() => visti.isNotEmpty);
    expect(visti.last, {'p1', 'p2'});
    await archivio.scegliSezione(Sezione.coppia);
    await finche(() => visti.last.length == 1);
    expect(visti.last, {'c1'});
    await ascolto.cancel();
    expect((await archivio.contiDellaSezione().first).map((c) => c.nome), ['Cointestato']);
    expect((await archivio.previsione.osserva().first).map((p) => p.nome), ['Coppia']);

    // la scelta resta su questo dispositivo, anche riaprendo l'app
    final riaperto = Archivio(db, utenteId: () => utente);
    await riaperto.caricaSezione();
    expect(await riaperto.sezione().first, Sezione.coppia);
    expect((await riaperto.contiDellaSezione().first).map((c) => c.nome), ['Cointestato']);
    expect(await db.getAll('SELECT * FROM ps_crud'), isEmpty, reason: 'la scelta non va sul server');
  });

  test('movimenti a mano: spesa, entrata, trasferimento tra spazi, modifica ed eliminazione', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut personale',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final contanti = await archivio.creaConto(
      spaceId: personale,
      nome: 'Contanti',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    final comune = await archivio.creaConto(
      spaceId: coppia,
      nome: 'Cointestato',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final cibo = idCategoria('spesa.alimentari.supermercato.supermercato');
    final giorno = DateTime(2026, 12, 5);

    await archivio.creaMovimento(
      accountId: contanti,
      entrata: false,
      importoCent: 1250,
      data: giorno,
      descrizione: 'Mercato',
      categoryId: cibo,
    );
    await archivio.creaMovimento(
      accountId: mio,
      entrata: true,
      importoCent: 5000,
      data: giorno,
      descrizione: 'Regalo',
    );
    await archivio.creaTrasferimento(daContoId: mio, aContoId: comune, importoCent: 30000, data: giorno);
    await archivio.creaTrasferimento(
      daContoId: mio,
      aContoId: contanti,
      importoCent: 5000,
      data: giorno,
      descrizione: 'Prelievo',
    );

    final elenco = await archivio.movimenti().first;
    expect(elenco, hasLength(6));
    expect(elenco.every((m) => m.manuale), isTrue);
    final mercato = elenco.firstWhere((m) => m.descrizione == 'Mercato');
    expect(mercato.importoCent, -1250);
    expect(mercato.categoryId, cibo);
    expect(
      elenco.firstWhere((m) => m.descrizione == 'Regalo').categoryId,
      idCategoria(CategoriePredefinite.entrataVaria),
    );
    // il trasferimento verso il cointestato: due gambe, una per spazio, fuori dai totali
    final versamento = elenco.where((m) => m.descrizione == 'Trasferimento').toList();
    expect(versamento.map((m) => m.importoCent).toSet(), {-30000, 30000});
    expect(versamento.map((m) => m.spaceId).toSet(), {personale, coppia});
    expect(versamento.first.girocontoId, versamento.last.girocontoId);
    final totali = await archivio.totaliMese(DateTime(2026, 12)).first;
    expect((totali.entrateCent, totali.usciteCent), (5000, 1250));
    final saldi = {for (final c in await archivio.conti().first) c.nome: c.saldoCent};
    expect(saldi, {'Cointestato': 30000, 'Revolut personale': 5000 - 30000 - 5000, 'Contanti': 5000 - 1250});
    final mieRighe = await db.getAll("SELECT pagato_da FROM transactions WHERE account_id = ?", [comune]);
    expect(mieRighe.single['pagato_da'], isNull, reason: 'sul cointestato decide la sezione coppia');

    // modifica: il trasferimento cambia anche l'altra gamba
    final prelievo = elenco.firstWhere((m) => m.descrizione == 'Prelievo' && m.importoCent < 0);
    await archivio.modificaMovimento(
      prelievo,
      importoCent: 6000,
      data: DateTime(2026, 12, 6),
      descrizione: 'Bancomat',
    );
    final dopo = await archivio.movimenti().first;
    final gambe = dopo.where((m) => m.girocontoId == prelievo.girocontoId).toList();
    expect(gambe.map((m) => (m.importoCent, m.descrizione, m.data)).toSet(), {
      (-6000, 'Bancomat', DateTime(2026, 12, 6)),
      (6000, 'Bancomat', DateTime(2026, 12, 6)),
    });
    await archivio.modificaMovimento(
      mercato,
      importoCent: 1500,
      data: giorno,
      descrizione: 'Mercato rionale',
    );
    final split = await archivio.righeDi(mercato.id);
    expect(split.single.importoCent, -1500);

    // eliminazione: anche l'altra gamba
    await archivio.eliminaMovimento(gambe.first);
    expect((await archivio.movimenti().first).where((m) => m.girocontoId == prelievo.girocontoId), isEmpty);
    // i movimenti importati non si modificano
    final importato = VoceMovimento(
      id: 'x',
      data: giorno,
      descrizione: 'Banca',
      importoCent: -100,
      tipo: 'uscita',
      conto: 'Revolut',
      categorie: '',
    );
    expect(() => archivio.eliminaMovimento(importato), throwsStateError);
    expect(
      () => archivio.creaMovimento(
        accountId: mio,
        entrata: false,
        importoCent: 0,
        data: giorno,
        descrizione: 'x',
      ),
      throwsArgumentError,
    );
  });

  test('dividere un movimento su più categorie e cambiare più movimenti insieme', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Personale',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final cibo = idCategoria('spesa.alimentari.supermercato.supermercato');
    final casa = idCategoria('spesa.shopping.acquisti.casa');
    final dicembre = DateTime(2026, 12, 3);
    for (final (d, euro) in [('Esselunga', 8000), ('Bar', 300), ('Pizzeria', 2500)]) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: euro,
        data: dicembre,
        descrizione: d,
      );
    }
    var elenco = await archivio.movimenti().first;
    final spesa = elenco.firstWhere((m) => m.descrizione == 'Esselunga');

    await archivio.dividiMovimento(spesa, [
      (categoryId: cibo, importoCent: -6000),
      (categoryId: casa, importoCent: -2000),
    ]);
    expect((await archivio.righeDi(spesa.id)).map((r) => r.importoCent), [-6000, -2000]);
    final perCategoria = await archivio.spesePerCategoria(DateTime(2026, 12)).first;
    expect(perCategoria[cibo], 6000);
    expect(perCategoria[casa], 2000);
    expect(
      () => archivio.dividiMovimento(spesa, [(categoryId: cibo, importoCent: -1000)]),
      throwsArgumentError,
      reason: 'la somma deve tornare',
    );
    expect(
      () => archivio.dividiMovimento(spesa, [
        (categoryId: cibo, importoCent: -9000),
        (categoryId: casa, importoCent: 1000),
      ]),
      throwsArgumentError,
      reason: 'segni diversi',
    );

    // categoria a piu' movimenti: quello diviso viene saltato
    elenco = await archivio.movimenti().first;
    final n = await archivio.assegnaCategoriaATutti(elenco, cibo);
    expect(n, 2);
    elenco = await archivio.movimenti().first;
    expect(elenco.firstWhere((m) => m.descrizione == 'Bar').categoryId, cibo);
    expect(elenco.firstWhere((m) => m.descrizione == 'Esselunga').numeroSplit, 2);
    final giri = await archivio.segnaTrasferimentoATutti(
      elenco.where((m) => m.descrizione != 'Esselunga'),
      trasferimento: true,
    );
    expect(giri, 2);
    expect((await archivio.movimenti().first).where((m) => m.giroconto), hasLength(2));
  });

  test('conti: modifica, archivio, ordine ed eliminazione solo senza movimenti', () async {
    final personale = await spazioPersonale();
    final a = await archivio.creaConto(
      spaceId: personale,
      nome: 'A',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final b = await archivio.creaConto(
      spaceId: personale,
      nome: 'B',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final c = await archivio.creaConto(
      spaceId: personale,
      nome: 'C',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    await archivio.creaMovimento(
      accountId: a,
      entrata: false,
      importoCent: 100,
      data: DateTime(2026, 12, 1),
      descrizione: 'x',
    );

    await archivio.modificaConto(
      a,
      nome: 'Revolut',
      tipo: 'corrente',
      istituto: 'Revolut',
      saldoInizialeCent: 10000,
      dataSaldoIniziale: DateTime(2026, 11, 1),
    );
    final dati = await archivio.datiConto(a);
    expect(
      (dati.nome, dati.saldoInizialeCent, dati.dataSaldoIniziale, dati.movimenti),
      ('Revolut', 10000, DateTime(2026, 11, 1), 1),
    );
    expect((await archivio.conti().first).firstWhere((x) => x.id == a).saldoCent, 9900);

    // all'inizio in ordine di nome: B, C, Revolut
    await archivio.spostaConto(c, su: true);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'B', 'Revolut']);
    await archivio.spostaConto(c, su: true);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'B', 'Revolut'], reason: 'gia\' primo');
    await archivio.spostaConto(a, su: true);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'Revolut', 'B']);

    await archivio.archiviaConto(b, archiviato: true);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'Revolut']);
    expect((await archivio.contiArchiviati().first).single.nome, 'B');
    await archivio.archiviaConto(b, archiviato: false);
    expect(await archivio.contiArchiviati().first, isEmpty);

    expect(() => archivio.eliminaConto(a), throwsStateError);
    await archivio.eliminaConto(b);
    expect((await archivio.conti().first).map((x) => x.nome), ['C', 'Revolut']);
  });

  test('banca: i prelievi al bancomat vanno nei Contanti dello stesso spazio', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final contanti = await archivio.creaConto(
      spaceId: personale,
      nome: 'Contanti',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    final esito = leggiMovimentiBanca([
      {
        'entry_reference': 'ATM1',
        'transaction_amount': {'currency': 'EUR', 'amount': '50.00'},
        'credit_debit_indicator': 'DBIT',
        'status': 'BOOK',
        'booking_date': '2026-12-04',
        'remittance_information': ['Prelievo contanti ATM Roma'],
      },
    ]);
    final r = await archivio.importaDaBanca(esito: esito, accountId: conto, nomeBanca: 'Revolut');
    expect(r.importati, 1);
    final saldi = {for (final c in await archivio.conti().first) c.id: c.saldoCent};
    expect(saldi[contanti], 5000);
    final totali = await archivio.totaliMese(DateTime(2026, 12)).first;
    expect(totali.usciteCent, 0, reason: 'un prelievo non è una spesa');
    // rileggere la banca non duplica
    final ancora = await archivio.importaDaBanca(esito: esito, accountId: conto, nomeBanca: 'Revolut');
    expect(ancora.importati, 0);
    expect(saldi[contanti], (await archivio.conti().first).firstWhere((c) => c.id == contanti).saldoCent);
  });

  test('banca: prelievo in attesa con le due gambe, e la stessa voce in attesa e contabilizzata', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final contanti = await archivio.creaConto(
      spaceId: personale,
      nome: 'Contanti',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    Map<String, dynamic> prelievo(String ref, String stato) => {
      'entry_reference': ref,
      'transaction_amount': {'currency': 'EUR', 'amount': '50.00'},
      'credit_debit_indicator': 'DBIT',
      'status': stato,
      'booking_date': '2026-12-04',
      'remittance_information': ['Prelievo contanti ATM Roma'],
    };
    Future<Map<String, int>> saldi() async => {
      for (final c in await archivio.conti().first) c.id: c.saldoCent,
    };
    Future<EsitoSalvataggio> leggi(List<Map<String, dynamic>> t) => archivio.importaDaBanca(
      esito: leggiMovimentiBanca(t),
      inAttesa: leggiMovimentiInAttesa(t),
      accountId: conto,
      nomeBanca: 'Revolut',
    );

    // in attesa: i soldi passano subito ai Contanti
    expect((await leggi([prelievo('P1', 'PDNG')])).inAttesa, 1);
    expect(await saldi(), {conto: -5000, contanti: 5000});
    // il prelievo non va a buon fine: spariscono tutte e due le gambe
    expect((await leggi([])).rientrati, 1);
    expect(await saldi(), {conto: 0, contanti: 0});
    expect(await archivio.movimenti().first, isEmpty);

    // la banca mostra per un momento la stessa voce in attesa e contabilizzata: conta una volta
    await leggi([prelievo('P2', 'PDNG')]);
    final doppia = await leggi([prelievo('P2', 'PDNG'), prelievo('P2', 'BOOK')]);
    expect((doppia.importati, doppia.confermati, doppia.inAttesa), (0, 1, 0));
    expect(await saldi(), {conto: -5000, contanti: 5000});
    expect((await archivio.movimenti().first).where((m) => m.inAttesa), isEmpty);
    expect(await archivio.movimenti().first, hasLength(2));
    final dopo = await leggi([prelievo('P2', 'BOOK')]);
    expect((dopo.importati, dopo.confermati, dopo.rientrati), (0, 0, 0));
    expect(await saldi(), {conto: -5000, contanti: 5000});
  });

  test('banca: togliere i movimenti arrivati da un collegamento che ha letto il conto sbagliato', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final contanti = await archivio.creaConto(
      spaceId: personale,
      nome: 'Contanti',
      tipo: 'contanti',
      dataSaldoIniziale: DateTime(2026),
    );
    final letti = [
      transazione(ref: 'x1', importo: '20.00', data: '2026-12-03', controparte: 'Negozio'),
      {
        'entry_reference': 'x2',
        'transaction_amount': {'currency': 'EUR', 'amount': '50.00'},
        'credit_debit_indicator': 'DBIT',
        'status': 'BOOK',
        'booking_date': '2026-12-04',
        'remittance_information': ['Prelievo contanti ATM Roma'],
      },
      transazione(ref: 'x3', importo: '5.00', data: '2026-12-05', stato: 'PDNG', controparte: 'Bar'),
    ];
    await archivio.importaDaBanca(
      esito: leggiMovimentiBanca(letti),
      inAttesa: leggiMovimentiInAttesa(letti),
      accountId: conto,
      nomeBanca: 'Revolut',
    );
    await archivio.aggiornaValore(
      conto,
      valoreCent: 1000,
      data: DateTime(2026, 12, 6),
      descrizione: descrizioneAllineamentoBanca,
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 300,
      data: DateTime(2026, 12, 6),
      descrizione: 'Spesa a mano',
    );
    expect(await archivio.movimenti().first, hasLength(6));

    // tolti: due contabilizzati, quello in attesa e la correzione (la gamba sui Contanti va con il prelievo)
    expect(await archivio.togliMovimentiBanca(conto), 4);
    final rimasti = await archivio.movimenti().first;
    expect(rimasti.map((m) => m.descrizione), ['Spesa a mano']);
    final saldi = {for (final c in await archivio.conti().first) c.id: c.saldoCent};
    expect((saldi[conto], saldi[contanti]), (-300, 0));
    expect(await archivio.togliMovimentiBanca(conto), 0);
  });

  test('avvisi: spese grandi, cointestato, addebiti doppi, budget, una volta sola', () async {
    const altra = '22222222-2222-2222-2222-222222222222';
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Casa');
    await db.execute("INSERT INTO profiles (id, nome) VALUES (?, 'Anna')", [altra]);
    final mio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final comune = await archivio.creaConto(
      spaceId: coppia,
      nome: 'Cointestato',
      tipo: 'corrente',
      dataSaldoIniziale: DateTime(2026),
    );
    final oggi = DateTime(2026, 12, 20, 10);
    final canale = CanaleFinto(programmabile: false);
    var primoPiano = false;
    final avvisi = GestoreAvvisi(
      archivio,
      canale,
      pronto: () => true,
      inPrimoPiano: () => primoPiano,
      oggi: () => oggi,
    );

    // un movimento gia' presente prima di attivare gli avvisi non e' una novita'
    await archivio.creaMovimento(
      accountId: mio,
      entrata: false,
      importoCent: 90000,
      data: DateTime(2026, 12, 19),
      descrizione: 'Affitto vecchio',
    );
    expect(await avvisi.controlla(), isEmpty);
    expect(canale.mostrate, isEmpty);

    // dalla banca: una spesa grande e un riepilogo dei nuovi
    final esito = leggiMovimentiBanca([
      transazione(ref: 'g1', importo: '230.00', data: '2026-12-20', info: 'Mediaworld'),
      transazione(ref: 'g2', importo: '49.99', data: '2026-12-19', info: 'AMAZON.IT'),
      transazione(ref: 'g3', importo: '49.99', data: '2026-12-20', info: 'AMAZON.IT'),
      transazione(ref: 'g4', importo: '8.00', data: '2026-12-20', info: 'Bar'),
    ]);
    await archivio.importaDaBanca(esito: esito, accountId: mio, nomeBanca: 'Revolut');
    // l'altra persona inserisce a mano una spesa sul cointestato
    final ristoranti = idCategoria('spesa.ristoranti_prova');
    await db.execute(
      'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) '
      "VALUES (?, NULL, 1, 'spesa', 'Ristoranti', 'spesa.ristoranti_prova')",
      [ristoranti],
    );
    await db.execute(
      'INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione, created_by) '
      "VALUES ('a1', ?, ?, '2026-12-20', -7000, 'uscita', 'registrato', 'Ristorante', ?)",
      [coppia, comune, altra],
    );
    await db.execute(
      'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) '
      "VALUES ('s1', ?, 'a1', ?, -7000)",
      [coppia, ristoranti],
    );
    // una spesa vecchia arrivata adesso non avvisa
    await db.execute(
      'INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione) '
      "VALUES ('v1', ?, ?, '2026-11-01', -99000, 'uscita', 'registrato', 'Vecchia')",
      [personale, mio],
    );
    final primi = await avvisi.controlla();
    expect(
      primi.map((a) => a.tipo),
      unorderedEquals([
        TipoAvviso.spesaGrande,
        TipoAvviso.spesaCointestato,
        TipoAvviso.addebitoDoppio,
        TipoAvviso.nuoviMovimenti,
      ]),
    );
    expect(
      canale.mostrate,
      unorderedEquals([
        'Spesa di 230,00 € | Mediaworld · Revolut',
        'Spesa sul conto cointestato: 70,00 € | Ristorante · Anna · Cointestato',
        'Possibile addebito doppio | AMAZON.IT: 49,99 € il 19/12 e il 20/12 · Revolut',
        '3 movimenti nuovi | -49,99 € AMAZON.IT · -49,99 € AMAZON.IT · -8,00 € Bar',
      ]),
    );

    // niente di nuovo: nessun avviso ripetuto
    expect(await avvisi.controlla(), isEmpty);

    // budget di coppia per i ristoranti: all'80% avvisa, poi quando lo supera
    await archivio.piani.impostaLimite(spaceId: coppia, categoryId: ristoranti, importoCent: 8500);
    primoPiano = true;
    final budget = await avvisi.controlla();
    expect(budget.map((a) => a.chiave), [startsWith('budget:')]);
    expect(budget.single.titolo, 'Budget al 82%: Ristoranti (Casa)');
    await archivio.creaMovimento(
      accountId: comune,
      entrata: false,
      importoCent: 2000,
      data: DateTime(2026, 12, 20),
      descrizione: 'Gelato',
      categoryId: ristoranti,
    );
    final superato = await avvisi.controlla();
    // con l'app aperta niente riepilogo dei nuovi; spesa piccola e mia: niente avviso
    expect(superato.map((a) => a.tipo), [TipoAvviso.budgetSuperato]);
    expect(await avvisi.controlla(), isEmpty);

    // soglie spente
    await archivio.avvisi.impostaSoglie(
      const SoglieAvvisi(
        nuoviMovimenti: false,
        spesaGrandeCent: 0,
        cointestatoCent: 0,
        addebitiDoppi: false,
        budget: false,
      ),
    );
    expect((await archivio.avvisi.soglie()).spesaGrandeCent, 0);
    await archivio.creaMovimento(
      accountId: mio,
      entrata: false,
      importoCent: 99900,
      data: DateTime(2026, 12, 20),
      descrizione: 'Divano',
    );
    expect(await avvisi.controlla(), isEmpty);
  });

  test('etichette: nomi senza doppioni, sui movimenti, rinomina che unisce, eliminazione', () async {
    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );
    await inviaModifiche(db, ScrittoreFinto());
    final movimenti = await archivio.movimenti().first;
    final pizza = movimenti.firstWhere((m) => m.descrizione == 'Pizzeria Esempio');
    final bar = movimenti.firstWhere((m) => m.descrizione == 'Bar Centrale');
    final e = archivio.etichette;

    final vacanza = await e.trovaOCrea(personale, '  Vacanza   Sicilia ');
    expect(vacanza.nome, 'Vacanza Sicilia');
    expect((await e.trovaOCrea(personale, 'vacanza sicilia')).id, vacanza.id);
    await e.aggiungi(transactionId: pizza.id, etichetta: vacanza);
    await e.aggiungi(transactionId: pizza.id, etichetta: vacanza); // gia' presente: niente doppioni
    await e.aggiungi(transactionId: bar.id, etichetta: vacanza);
    final cene = await e.trovaOCrea(personale, 'Cene');
    await e.aggiungi(transactionId: pizza.id, etichetta: cene);

    expect((await e.diMovimento(pizza.id).first).map((x) => x.nome), ['Cene', 'Vacanza Sicilia']);
    var aggiornati = {for (final m in await archivio.movimenti().first) m.id: m};
    expect(aggiornati[pizza.id]!.etichette, ['Cene', 'Vacanza Sicilia']);
    expect(aggiornati[bar.id]!.etichette, ['Vacanza Sicilia']);

    // al server vanno etichette e collegamenti
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori['tags'], hasLength(2));
    expect(scrittore.valori['transaction_tags'], hasLength(3));
    expect(scrittore.valori['transaction_tags']!.every((v) => v['space_id'] == personale), isTrue);

    // togliere da un movimento
    await e.togli(transactionId: bar.id, tagId: vacanza.id);
    expect(await e.diMovimento(bar.id).first, isEmpty);

    // rinominare "Cene" in "vacanza sicilia" unisce le due etichette
    await e.rinomina(cene, 'vacanza sicilia');
    expect((await e.elenco(spaceId: personale).first).map((x) => x.nome), ['Vacanza Sicilia']);
    expect((await e.diMovimento(pizza.id).first).map((x) => x.id), [vacanza.id]);

    await e.elimina(vacanza.id);
    expect(await e.elenco().first, isEmpty);
    aggiornati = {for (final m in await archivio.movimenti().first) m.id: m};
    expect(aggiornati[pizza.id]!.etichette, isEmpty);
  });

  test('ricerca avanzata: periodo, importo, tipo, conto, categoria con le sottocategorie, etichetta', () {
    final albero = AlberoCategorie([
      Categoria(id: 'casa', parentId: null, livello: 1, tipo: 'spesa', nome: 'Casa'),
      Categoria(id: 'utenze', parentId: 'casa', livello: 2, tipo: 'spesa', nome: 'Utenze'),
      Categoria(id: 'gas', parentId: 'utenze', livello: 3, tipo: 'spesa', nome: 'Gas'),
      Categoria(id: 'cibo', parentId: null, livello: 1, tipo: 'spesa', nome: 'Cibo'),
    ]);
    VoceMovimento voce(
      String id,
      DateTime data,
      int importo, {
      String tipo = 'uscita',
      String conto = 'a',
      List<String> categorie = const [],
      List<String> etichette = const [],
      int scontrini = 0,
      String descrizione = '',
    }) => VoceMovimento(
      id: id,
      data: data,
      descrizione: descrizione,
      importoCent: importo,
      tipo: tipo,
      conto: 'Conto $conto',
      categorie: '',
      accountId: conto,
      categoryId: categorie.length == 1 ? categorie.single : null,
      categoryIds: categorie,
      etichette: etichette,
      numeroScontrini: scontrini,
    );
    final tutti = [
      voce(
        'gas',
        DateTime(2026, 11, 10),
        -6000,
        categorie: ['gas'],
        scontrini: 1,
        descrizione: 'Bolletta gas',
      ),
      voce('pizza', DateTime(2026, 11, 22), -1850, categorie: ['cibo'], etichette: ['Vacanza Sicilia']),
      voce('stipendio', DateTime(2026, 12, 1), 180000, tipo: 'entrata', conto: 'b'),
      voce('giro', DateTime(2026, 12, 2), -50000, tipo: 'giroconto'),
      voce('rimborso', DateTime(2026, 12, 3), 799, tipo: 'rimborso', categorie: ['cibo']),
    ];
    List<String> trova(FiltroMovimenti f) => [
      for (final m in tutti)
        if (f.corrisponde(m, albero: albero)) m.id,
    ];

    expect(trova(const FiltroMovimenti()), hasLength(5));
    expect(const FiltroMovimenti().vuoto, isTrue);
    expect(trova(FiltroMovimenti(dal: DateTime(2026, 11, 22), al: DateTime(2026, 12, 1))), [
      'pizza',
      'stipendio',
    ]);
    expect(trova(const FiltroMovimenti(minimoCent: 1000, massimoCent: 6000)), ['gas', 'pizza']);
    expect(trova(const FiltroMovimenti(tipo: TipoCercato.uscite)), ['gas', 'pizza']);
    expect(trova(const FiltroMovimenti(tipo: TipoCercato.entrate)), ['stipendio', 'rimborso']);
    expect(trova(const FiltroMovimenti(tipo: TipoCercato.giroconti)), ['giro']);
    expect(trova(const FiltroMovimenti(accountId: 'b')), ['stipendio']);
    // "Casa" comprende Utenze > Gas
    expect(trova(const FiltroMovimenti(categoryId: 'casa')), ['gas']);
    expect(trova(const FiltroMovimenti(categoryId: 'cibo')), ['pizza', 'rimborso']);
    expect(trova(const FiltroMovimenti(etichetta: 'vacanza sicilia')), ['pizza']);
    expect(trova(const FiltroMovimenti(soloConScontrino: true)), ['gas']);
    expect(trova(const FiltroMovimenti(testo: 'sicilia')), ['pizza']);
    expect(trova(const FiltroMovimenti(testo: 'bolletta')), ['gas']);
    expect(trova(const FiltroMovimenti(testo: '18,50')), ['pizza']);

    final f = const FiltroMovimenti(categoryId: 'cibo', minimoCent: 100, testo: 'x');
    expect(f.avanzati, 2);
    expect(f.copia(categoryId: null).categoryId, isNull);
    expect(f.copia(categoryId: null).minimoCent, 100);
    expect(f.senzaAvanzati().avanzati, 0);
    expect(f.senzaAvanzati().testo, 'x');

    // totali come nel cruscotto: giroconti esclusi, rimborsi sottratti
    final totali = TotaliRicerca(tutti);
    expect(totali.numero, 5);
    expect(totali.usciteCent, 6000 + 1850 - 799);
    expect(totali.entrateCent, 180000);
  });

  test('scontrini: file sul dispositivo, invio in coda, download, eliminazione', () async {
    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );
    await inviaModifiche(db, ScrittoreFinto());
    final pizza = (await archivio.movimenti().first).firstWhere((m) => m.descrizione == 'Pizzeria Esempio');
    final remoto = StorageFinto()..errore = const SocketException('rete assente');
    final scontrini = ArchivioScontrini(
      db,
      cartella: Directory('${cartella.path}/scontrini'),
      remoto: remoto,
    );
    final foto = Uint8List.fromList(List.generate(2000, (i) => i % 256));

    // formati non accettati
    await expectLater(
      scontrini.aggiungi(spaceId: personale, transactionId: pizza.id, byte: foto, estensione: 'exe'),
      throwsArgumentError,
    );
    await expectLater(
      scontrini.aggiungi(
        spaceId: personale,
        transactionId: pizza.id,
        byte: Uint8List(maxByteScontrino + 1),
        estensione: 'jpg',
      ),
      throwsArgumentError,
    );

    // senza rete il file resta sul dispositivo, in coda
    final s = await scontrini.aggiungi(
      spaceId: personale,
      transactionId: pizza.id,
      byte: foto,
      estensione: 'JPEG',
    );
    await scontrini.invia();
    expect(s.percorso, '$personale/${pizza.id}/${s.id}.jpg');
    expect(s.mime, 'image/jpeg');
    expect(remoto.file, isEmpty);
    expect(scontrini.errore.value, contains('rete assente'));
    expect(await scontrini.inCoda().first, 1);
    var elenco = await scontrini.diMovimento(pizza.id).first;
    expect(elenco.single.daInviare, isTrue);
    expect(await (await scontrini.file(elenco.single))!.readAsBytes(), foto);
    expect((await archivio.movimenti().first).firstWhere((m) => m.id == pizza.id).numeroScontrini, 1);

    // la riga va al server con la sincronizzazione; la coda dei file resta solo qui
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    expect(scrittore.valori.keys, ['attachments']);
    expect(scrittore.valori['attachments']!.single['percorso'], s.percorso);
    expect(scrittore.valori['attachments']!.single['dimensione_byte'], foto.length);

    // torna la rete
    remoto.errore = null;
    await scontrini.invia();
    expect(remoto.file[s.percorso], foto);
    expect(await scontrini.inCoda().first, 0);
    expect(scontrini.errore.value, isNull);
    elenco = await scontrini.diMovimento(pizza.id).first;
    expect(elenco.single.daInviare, isFalse);

    // su un altro dispositivo il file manca e viene scaricato
    final altro = ArchivioScontrini(db, cartella: Directory('${cartella.path}/altro'), remoto: remoto);
    final scaricato = await altro.file(elenco.single);
    expect(scaricato!.path, startsWith('${cartella.path}/altro'));
    expect(await scaricato.readAsBytes(), foto);

    // eliminazione: via dal movimento, dal dispositivo e dal server
    await scontrini.elimina(elenco.single);
    await scontrini.invia();
    expect(await scontrini.diMovimento(pizza.id).first, isEmpty);
    expect(remoto.file, isEmpty);
    expect(File('${cartella.path}/scontrini/${s.percorso}').existsSync(), isFalse);
    expect((await archivio.movimenti().first).firstWhere((m) => m.id == pizza.id).numeroScontrini, 0);
  });

  test('backup completo e ripristino in un account nuovo', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final cointestato = await archivio.creaConto(
      spaceId: coppia,
      nome: 'Revolut cointestato',
      tipo: 'corrente',
    );
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut personale', tipo: 'corrente');
    await archivio.importaRevolut(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: mio},
      nomeFile: 'estratto.csv',
    );
    final pizza = (await archivio.movimenti().first).firstWhere((m) => m.descrizione == 'Pizzeria Esempio');
    final vacanza = await archivio.etichette.trovaOCrea(personale, 'Vacanza');
    await archivio.etichette.aggiungi(transactionId: pizza.id, etichetta: vacanza);
    final remoto = StorageFinto();
    final scontrini = ArchivioScontrini(db, cartella: Directory('${cartella.path}/s1'), remoto: remoto);
    final foto = Uint8List.fromList(List.generate(500, (i) => i % 251));
    final s = await scontrini.aggiungi(
      spaceId: personale,
      transactionId: pizza.id,
      byte: foto,
      estensione: 'jpg',
    );
    await scontrini.invia();
    await inviaModifiche(db, ScrittoreFinto());

    final backup = ArchivioBackup(archivio, scontrini: scontrini);
    final file = await backup.crea(adesso: DateTime(2026, 12, 8), comprimi: ZLibEncoder(raw: true).convert);
    expect(file.movimenti, 12);
    expect(file.scontrini, 1);
    expect(file.scontriniMancanti, 0);
    final contenuto = leggiZip(file.byte, decomprimi: ZLibDecoder(raw: true).convert);
    expect(contenuto.keys, containsAll(['dati.json', 'movimenti.xlsx', 'scontrini/${s.percorso}']));
    final letto = backup.leggi(file.byte, decomprimi: ZLibDecoder(raw: true).convert);
    expect(letto.utenteId, utente);
    expect(letto.righe('accounts'), hasLength(2));

    // nello stesso account non cambia nulla
    final stesso = await backup.ripristina(file.byte, decomprimi: ZLibDecoder(raw: true).convert);
    expect(stesso.righe, 0);
    expect(stesso.giaPresenti, greaterThan(12));
    expect(await db.getNextCrudTransaction(), isNull);

    // nuovo progetto: altro utente, altro spazio personale, nessuna coppia
    const nuovo = '55555555-5555-5555-5555-555555555555';
    final db2 = PowerSyncDatabase(schema: schema, path: '${cartella.path}/nuovo.db');
    await db2.initialize();
    addTearDown(db2.close);
    final archivio2 = Archivio(db2, utenteId: () => nuovo);
    await db2.execute(
      "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES ('88888888-0000-0000-0000-000000000001', 'Personale', 'personale', ?)",
      [nuovo],
    );
    await inviaModifiche(db2, ScrittoreFinto());
    final remoto2 = StorageFinto();
    final scontrini2 = ArchivioScontrini(db2, cartella: Directory('${cartella.path}/s2'), remoto: remoto2);
    final esitoNuovo = await ArchivioBackup(
      archivio2,
      scontrini: scontrini2,
    ).ripristina(file.byte, decomprimi: ZLibDecoder(raw: true).convert);
    expect(esitoNuovo.movimenti, 12);
    expect(esitoNuovo.spaziCreati, 1);
    expect(esitoNuovo.scontrini, 1);
    expect(esitoNuovo.creatoIl, DateTime(2026, 12, 8));

    final spazi2 = await archivio2.spazi().first;
    expect(spazi2.map((x) => x.nome), ['Coppia', 'Personale']);
    final conti2 = {for (final c in await archivio2.conti().first) c.nome: c};
    final conti1 = {for (final c in await archivio.conti().first) c.nome: c};
    expect(conti2['Revolut personale']!.saldoCent, conti1['Revolut personale']!.saldoCent);
    expect(conti2['Revolut personale']!.spaceId, '88888888-0000-0000-0000-000000000001');
    expect(conti2['Revolut cointestato']!.id, cointestato);
    expect(conti2['Revolut cointestato']!.spaceId, spazi2.first.id);
    final mov2 = await archivio2.movimenti().first;
    expect(mov2, hasLength(12));
    final pizza2 = mov2.firstWhere((m) => m.id == pizza.id);
    expect(pizza2.etichette, ['Vacanza']);
    expect(pizza2.numeroScontrini, 1);
    final creatori = await db2.getAll('SELECT DISTINCT created_by FROM transactions');
    expect(creatori.map((r) => r['created_by']), [nuovo]);

    // lo scontrino e' nella cartella del nuovo spazio e va al nuovo server
    final s2 = (await scontrini2.diMovimento(pizza.id).first).single;
    expect(s2.percorso, startsWith('88888888-0000-0000-0000-000000000001/'));
    expect(remoto2.file[s2.percorso], foto);

    // al server vanno prima lo spazio di coppia e i conti, poi i movimenti
    final scrittore = ScrittoreFinto();
    await inviaModifiche(db2, scrittore);
    final ordine = [for (final c in scrittore.chiamate) c.split(' ')[1]];
    expect(ordine.first, 'spaces');
    expect(ordine.indexOf('accounts'), lessThan(ordine.indexOf('transactions')));
    expect(ordine.lastIndexOf('transactions'), lessThan(ordine.indexOf('transaction_splits')));

    // ripristinare di nuovo non crea doppioni
    final ancora = await ArchivioBackup(
      archivio2,
      scontrini: scontrini2,
    ).ripristina(file.byte, decomprimi: ZLibDecoder(raw: true).convert);
    expect(ancora.righe, 0);
    expect(ancora.spaziCreati, 0);
  });

  test('un file qualsiasi non viene preso per un backup', () {
    final backup = ArchivioBackup(archivio);
    expect(() => backup.leggi(Uint8List.fromList(utf8.encode('ciao'))), throwsFormatException);
    final zip = creaZip({'altro.txt': utf8.encode('x')});
    expect(() => backup.leggi(zip), throwsFormatException);
  });

  test('PIN: impronta salata, mai in chiaro', () {
    final a = codificaPin('1234', iterazioni: 1000);
    final b = codificaPin('1234', iterazioni: 1000);
    expect(a, isNot(b)); // sale diverso
    expect(a, isNot(contains('1234')));
    expect(pinGiusto('1234', a), isTrue);
    expect(pinGiusto('1235', a), isFalse);
    expect(pinGiusto('1234', 'rovinato'), isFalse);
    expect(pinValido('123'), isFalse);
    expect(pinValido('12345678'), isTrue);
    expect(pinValido('123456789'), isFalse);
    expect(pinValido('12a4'), isFalse);
    // vettore di prova PBKDF2-HMAC-SHA256 (RFC 7914): "passwd" / "salt", 1 iterazione
    expect(
      pbkdf2('passwd'.codeUnits, 'salt'.codeUnits, 1).map((x) => x.toRadixString(16).padLeft(2, '0')).join(),
      '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc',
    );
  });

  test('blocco: parte bloccata, tentativi, rientro dopo i minuti, impronta, togli', () async {
    var adesso = DateTime(2026, 12, 8, 10);
    final impronta = BiometriaFinta();
    var blocco = GestoreBlocco(db, biometria: impronta, orologio: () => adesso);
    await blocco.carica();
    expect(blocco.caricato, isTrue);
    expect(blocco.bloccato, isFalse); // nessun PIN
    blocco.fuori();
    adesso = adesso.add(const Duration(hours: 1));
    blocco.dentro();
    expect(blocco.bloccato, isFalse);

    await expectLater(blocco.impostaPin('12'), throwsArgumentError);
    await blocco.impostaPin('2468');
    expect(blocco.impostazioni.attivo, isTrue);
    final salvato = await db.get("SELECT valore FROM impostazioni WHERE id = 'blocco_pin'");
    expect(salvato['valore'], isNot(contains('2468')));
    // il blocco resta su questo dispositivo: niente da inviare al server
    expect(await db.getNextCrudTransaction(), isNull);

    // riaprendo l'app parte bloccata
    blocco = GestoreBlocco(db, biometria: impronta, orologio: () => adesso);
    await blocco.carica();
    expect(blocco.bloccato, isTrue);
    for (var i = 0; i < GestoreBlocco.maxTentativi; i++) {
      expect(blocco.sbloccaConPin('0000'), isFalse);
    }
    expect(blocco.attesa, greaterThan(0));
    expect(blocco.sbloccaConPin('2468'), isFalse); // deve aspettare
    adesso = adesso.add(GestoreBlocco.pausa);
    expect(blocco.attesa, 0);
    expect(blocco.sbloccaConPin('2468'), isTrue);
    expect(blocco.bloccato, isFalse);

    // fuori per meno di un minuto: resta aperta; di piu': si blocca
    blocco.fuori();
    adesso = adesso.add(const Duration(seconds: 30));
    blocco.dentro();
    expect(blocco.bloccato, isFalse);
    blocco.fuori();
    adesso = adesso.add(const Duration(minutes: 2));
    blocco.dentro();
    expect(blocco.bloccato, isTrue);

    // impronta: solo se attivata
    expect(await blocco.sbloccaConBiometria(), isFalse);
    expect(impronta.chiamate, 0);
    await blocco.impostaBiometria(true);
    impronta.esito = EsitoBiometria.annullata;
    expect(await blocco.sbloccaConBiometria(), isFalse);
    expect(blocco.problemaBiometria, isNull); // riquadro chiuso: nessun messaggio
    impronta.esito = EsitoBiometria.bloccata;
    expect(await blocco.sbloccaConBiometria(), isFalse);
    expect(blocco.problemaBiometria, 'Troppi tentativi con l\'impronta: usa il PIN o riprova più tardi.');
    expect(blocco.bloccato, isTrue);
    impronta.esito = EsitoBiometria.riuscita;
    expect(await blocco.sbloccaConBiometria(), isTrue);
    expect(blocco.problemaBiometria, isNull);
    expect(blocco.bloccato, isFalse);
    // chiudere il riquadro o scegliere il PIN non finisce nel registro degli errori
    expect(esitoBiometria(LocalAuthExceptionCode.userCanceled), EsitoBiometria.annullata);
    expect(esitoBiometria(LocalAuthExceptionCode.userRequestedFallback), EsitoBiometria.annullata);
    expect(esitoBiometria(LocalAuthExceptionCode.biometricLockout), EsitoBiometria.bloccata);
    expect(esitoBiometria(LocalAuthExceptionCode.noBiometricsEnrolled), EsitoBiometria.nonConfigurata);
    expect(esitoBiometria(LocalAuthExceptionCode.deviceError), EsitoBiometria.errore);

    // "subito"
    await blocco.impostaMinuti(0);
    blocco.fuori();
    blocco.dentro();
    expect(blocco.bloccato, isTrue);

    await blocco.togli();
    expect(blocco.bloccato, isFalse);
    expect(blocco.impostazioni.attivo, isFalse);
    expect(blocco.impostazioni.biometria, isFalse);
  });
  test('spese detraibili: voci, rimborsi, divisioni, anni, file per il CAF con gli scontrini', () async {
    final spazio = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut', tipo: 'corrente');
    for (final (chiave, parent, livello, rif) in [
      ('spesa.salute', null, 1, null),
      ('spesa.salute.farmacia', 'spesa.salute', 2, 'Spese sanitarie'),
      ('spesa.salute.farmacia.farmaci', 'spesa.salute.farmacia', 3, null),
      ('spesa.animali', null, 1, null),
      ('spesa.animali.veterinario', 'spesa.animali', 2, 'Spese veterinarie'),
      ('spesa.svago', null, 1, null),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, rif_730) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          'spesa',
          chiave.split('.').last,
          chiave,
          rif,
        ],
      );
    }
    var n = 0;
    Future<String> movimento(
      String data,
      int cent,
      String descrizione,
      List<(String, int)> parti, {
      String tipo = 'uscita',
      bool eliminato = false,
    }) async {
      final id = 'det${n++}';
      await db.execute(
        'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, descrizione, deleted_at) '
        "VALUES (?, ?, ?, ?, 'registrato', ?, ?, ?, ?)",
        [id, spazio, conto, tipo, data, cent, descrizione, eliminato ? '2026-01-01' : null],
      );
      for (final (i, (categoria, importo)) in parti.indexed) {
        await db.execute(
          'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) '
          'VALUES (?, ?, ?, ?, ?)',
          ['$id-$i', spazio, id, idCategoria(categoria), parti.length == 1 ? null : importo],
        );
      }
      return id;
    }

    final farmacia = await movimento('2025-03-02', -4550, 'Farmacia Centrale', [
      ('spesa.salute.farmacia.farmaci', -4550),
    ]);
    final veterinario = await movimento('2025-06-10', -60000, 'Clinica: Fido/Gatto', [
      ('spesa.animali.veterinario', -60000),
    ]);
    await movimento('2025-07-01', -10000, 'Supermercato con farmacia', [
      ('spesa.salute.farmacia.farmaci', -3000),
      ('spesa.svago', -7000),
    ]);
    await movimento('2025-08-01', 1000, 'Reso farmacia', [
      ('spesa.salute.farmacia.farmaci', 1000),
    ], tipo: 'rimborso');
    await movimento('2025-09-01', -9999, 'Eliminato', [('spesa.salute.farmacia', -9999)], eliminato: true);
    await movimento('2026-01-05', -2000, 'Farmacia', [('spesa.salute.farmacia', -2000)]);

    final scontrini = ArchivioScontrini(db, cartella: Directory('${cartella.path}/scontrini_730'));
    final foto = Uint8List.fromList(List.generate(300, (i) => i % 256));
    await scontrini.aggiungi(spaceId: spazio, transactionId: farmacia, byte: foto, estensione: 'jpg');
    await scontrini.aggiungi(spaceId: spazio, transactionId: veterinario, byte: foto, estensione: 'pdf');
    await scontrini.aggiungi(spaceId: spazio, transactionId: veterinario, byte: foto, estensione: 'pdf');

    expect(annoDetraibiliPredefinito(DateTime(2026, 9, 30)), 2025);
    expect(annoDetraibiliPredefinito(DateTime(2026, 10, 1)), 2026);

    final dati = await archivio.detraibili(2025).first;
    expect(dati.anni, [2026, 2025]);
    expect(dati.spese.map((s) => '${s.descrizione} ${s.voce} ${s.importoCent}'), [
      'Farmacia Centrale Spese sanitarie 4550',
      'Clinica: Fido/Gatto Spese veterinarie 60000',
      'Supermercato con farmacia Spese sanitarie 3000',
      'Reso farmacia Spese sanitarie -1000',
    ]);
    expect(dati.totaleCent, 66550);
    // sanitarie 65,50 sotto la franchigia; veterinarie: 550 - 129,11 al 19%
    expect(dati.detrazioneCent, 7997);
    expect(dati.senzaScontrino.map((s) => s.descrizione), ['Supermercato con farmacia']);
    expect(dati.scontrini[veterinario], hasLength(2));

    final soloExcel = await archivio.fileDetraibili(dati);
    expect(soloExcel.nome, 'Spese_detraibili_2025.xlsx');
    expect(soloExcel.zip, isFalse);

    final file = await archivio.fileDetraibili(dati, archivioScontrini: scontrini);
    expect(file.nome, 'Spese_detraibili_2025.zip');
    expect(file.scontrini, 3);
    expect(file.mancanti, 0);
    final contenuto = leggiZip(file.byte);
    expect(contenuto.keys, [
      'Spese_detraibili_2025.xlsx',
      'scontrini/2025-03-02 Farmacia Centrale.jpg',
      'scontrini/2025-06-10 Clinica Fido Gatto.pdf',
      'scontrini/2025-06-10 Clinica Fido Gatto (2).pdf',
    ]);
    expect(contenuto['scontrini/2025-03-02 Farmacia Centrale.jpg'], foto);
    final elenco = utf8.decode(
      leggiZip(contenuto['Spese_detraibili_2025.xlsx']!)['xl/worksheets/sheet2.xml']!,
    );
    expect(
      elenco,
      contains(
        'scontrini/2025-06-10 Clinica Fido Gatto.pdf, scontrini/2025-06-10 Clinica Fido Gatto (2).pdf',
      ),
    );
  });
  test('letture del contatore: consumi, prezzo dalle bollette, eliminazione e invio al server', () async {
    final spazio = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: spazio, nome: 'Revolut', tipo: 'corrente');
    await db.execute(
      'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, NULL, 1, ?, ?, ?)',
      [idCategoria('spesa.casa.utenze.gas'), 'spesa', 'Gas', 'spesa.casa.utenze.gas'],
    );
    final (gas, _) = await archivio.scadenze.salva(
      spaceId: spazio,
      tipo: 'bolletta',
      nome: 'Gas',
      importoCent: -6000,
      importoStimato: true,
      frequenza: Frequenza.bimestrale,
      inizio: DateTime(2025, 3, 20),
      accountId: conto,
      categoryId: idCategoria('spesa.casa.utenze.gas'),
    );
    final scadenza = (await archivio.scadenze.elenco()).single;
    expect(unitaPerVoce(voceDaCategoria(scadenza.chiaveCategoria)?.chiave), 'Smc');

    // bollette pagate e collegate alla scadenza
    for (var m = 2; m <= 12; m += 2) {
      await db.execute(
        'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, descrizione, recurrence_id) '
        "VALUES (?, ?, ?, 'uscita', 'registrato', ?, -6000, 'Bolletta gas', ?)",
        ['bol$m', spazio, conto, DateTime(2025, 1 + m, 20).toIso8601String().substring(0, 10), gas],
      );
    }
    Future<AnalisiConsumi> consumi() =>
        archivio.consumi(gas, unita: 'Smc', oggi: () => DateTime(2026, 6, 1)).first;
    expect((await consumi()).letture, isEmpty);
    for (var m = 0; m <= 12; m += 2) {
      final giorno = DateTime(2025, 1 + m, 1);
      await archivio.aggiungiLettura(
        spaceId: spazio,
        recurrenceId: gas,
        data: giorno,
        lettura: 100.0 + giorno.difference(DateTime(2025)).inDays * 2,
        unita: 'Smc',
      );
    }
    await expectLater(
      archivio.aggiungiLettura(
        spaceId: spazio,
        recurrenceId: gas,
        data: DateTime(2026),
        lettura: -1,
        unita: 'Smc',
      ),
      throwsArgumentError,
    );
    final a = await consumi();
    expect(a.unita, 'Smc');
    expect(a.letture, hasLength(7));
    expect(a.periodi, hasLength(6));
    expect(a.alGiorno, closeTo(2, 1e-9));
    // 360 euro per 730 Smc: circa 0,493 euro/Smc
    expect(a.costoDaBollette, isTrue);
    expect(a.costoUnitarioMillesimi, 493);

    await archivio.eliminaLettura(a.letture.first.id);
    expect((await consumi()).letture, hasLength(6));

    final scrittore = ScrittoreFinto();
    await inviaModifiche(db, scrittore);
    final inviate = scrittore.valori['bill_readings']!;
    expect(inviate.first['unita'], 'Smc');
    expect(inviate.first['recurrence_id'], gas);
    expect(inviate.first['lettura'], 100.0);
    expect(scrittore.chiamate.where((c) => c.contains('bill_readings')), isNotEmpty);
  });
  test('beni e debiti: valore aggiornato senza spese né entrate, fuori dai soldi disponibili', () async {
    final spazio = await spazioPersonale();
    final partenza = DateTime(2026, 1, 1);
    await archivio.creaConto(
      spaceId: spazio,
      nome: 'Conto',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: partenza,
    );
    final auto = await archivio.creaConto(
      spaceId: spazio,
      nome: 'Auto',
      tipo: 'investimenti',
      saldoInizialeCent: 1500000,
      dataSaldoIniziale: partenza,
    );
    await archivio.creaConto(
      spaceId: spazio,
      nome: 'Mutuo',
      tipo: 'prestito',
      saldoInizialeCent: -12000000,
      dataSaldoIniziale: partenza,
    );

    final id = await archivio.aggiornaValore(auto, valoreCent: 1400000, data: DateTime(2026, 6, 1));
    expect(id, isNotNull);
    final movimento = await db.get(
      'SELECT tipo, importo_cent, descrizione, giroconto_id FROM transactions WHERE id = ?',
      [id],
    );
    expect(movimento['tipo'], 'giroconto');
    expect(movimento['importo_cent'], -100000);
    expect(movimento['descrizione'], descrizioneAggiornamentoValore);
    expect(movimento['giroconto_id'], isNull);
    expect(await archivio.aggiornaValore(auto, valoreCent: 1400000, data: DateTime(2026, 6, 2)), isNull);
    await expectLater(
      archivio.aggiornaValore(auto, valoreCent: 1, data: DateTime(2025, 12, 31)),
      throwsArgumentError,
    );

    final tutto = await archivio.patrimonio.calcola(dal: DateTime(2026, 6, 1), al: DateTime(2026, 6, 2));
    expect(tutto.perGruppo(), {
      GruppoPatrimonio.liquidita: 100000,
      GruppoPatrimonio.investimenti: 1400000,
      GruppoPatrimonio.debiti: -12000000,
    });
    expect(tutto.attuale, 100000 + 1400000 - 12000000);
    final liquidi = await archivio.patrimonio.calcola(
      dal: DateTime(2026, 6, 1),
      al: DateTime(2026, 6, 2),
      soloLiquidi: true,
    );
    expect(liquidi.attuale, 100000);
    // non e' una spesa
    final analisi = await archivio.analisi(da: DateTime(2026, 6), a: DateTime(2026, 6)).first;
    final giugno = analisi.totali[chiaveMese(DateTime(2026, 6))];
    expect((giugno?.entrateCent ?? 0, giugno?.usciteCent ?? 0), (0, 0));
  });
  test('coppia: reddito medio per le quote, resoconto del mese e avviso a inizio mese', () async {
    const lei = '22222222-2222-2222-2222-222222222222';
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    await db.execute(
      "INSERT INTO space_members (id, space_id, user_id, ruolo, created_at) VALUES "
      "('m1', ?, ?, 'owner', '2026-12-01'), ('m2', ?, ?, 'owner', '2026-12-02')",
      [coppia, utente, coppia, lei],
    );
    for (final (chiave, parent, livello, tipo) in [
      ('entrata.lavoro', null, 1, 'entrata'),
      ('entrata.lavoro.stipendio', 'entrata.lavoro', 2, 'entrata'),
      ('spesa.alimentari', null, 1, 'spesa'),
      ('spesa.alimentari.supermercato', 'spesa.alimentari', 2, 'spesa'),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          tipo,
          chiave == 'spesa.alimentari' ? 'Alimentari' : chiave.split('.').last,
          chiave,
        ],
      );
    }
    final comune = await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
    final casa = await archivio.creaConto(spaceId: coppia, nome: 'Casa', tipo: 'investimenti');
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Personale', tipo: 'corrente');
    var n = 0;
    Future<void> mov(
      String conto,
      String spazio,
      String data,
      int cent,
      String tipo,
      String descrizione, {
      String? categoria,
    }) async {
      final id = 'r${n++}';
      await db.execute(
        "INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione) "
        "VALUES (?, ?, ?, ?, ?, ?, 'registrato', ?)",
        [id, spazio, conto, data, cent, tipo, descrizione],
      );
      if (categoria != null) {
        await db.execute(
          'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id) VALUES (?, ?, ?, ?)',
          ['s$id', spazio, id, idCategoria(categoria)],
        );
      }
    }

    for (final (data, cent) in [('2026-09-27', 180000), ('2026-10-27', 180000), ('2026-11-27', 210000)]) {
      await mov(
        mio,
        personale,
        data,
        cent,
        'entrata',
        'AZIENDA ESEMPIO SPA',
        categoria: 'entrata.lavoro.stipendio',
      );
    }
    await mov(mio, personale, '2026-11-05', 5000, 'entrata', 'Regalo');
    await mov(
      mio,
      personale,
      '2026-08-27',
      999999,
      'entrata',
      'Troppo vecchio',
      categoria: 'entrata.lavoro.stipendio',
    );
    expect(await archivio.coppia.redditoMedioMensile(oggi: DateTime(2026, 12, 3)), 190000);
    expect(await archivio.coppia.redditoMedioMensile(oggi: DateTime(2026, 6, 3)), isNull);

    await mov(comune, coppia, '2026-11-01', 100000, 'entrata', 'MARIO ROSSI');
    await mov(comune, coppia, '2026-11-01', 60000, 'entrata', 'ANNA BIANCHI');
    await mov(
      comune,
      coppia,
      '2026-11-03',
      -8000,
      'uscita',
      'Esselunga',
      categoria: 'spesa.alimentari.supermercato',
    );
    await mov(comune, coppia, '2026-11-10', -2000, 'uscita', 'Edicola');
    await mov(
      comune,
      coppia,
      '2026-10-15',
      -5000,
      'uscita',
      'Coop',
      categoria: 'spesa.alimentari.supermercato',
    );
    await mov(casa, coppia, '2026-11-20', -300000, 'giroconto', 'Aggiornamento del valore');
    var dati = (await archivio.coppia.calcola())!;
    await archivio.coppia.impostaMembro(dati, dati.io!, nomeBanca: 'Mario Rossi');
    await archivio.coppia.impostaMembro(dati, dati.altro!, nomeBanca: 'ANNA BIANCHI');
    dati = (await archivio.coppia.calcola())!;
    await archivio.coppia.impostaMembro(dati, dati.io!, quota: quotaDaRedditi(190000, 126667));
    await archivio.coppia.aggiungiVoce(
      spaceId: coppia,
      tipo: 'spesa_condivisa',
      userId: utente,
      importoCent: 4000,
      data: DateTime(2026, 11, 4),
      descrizione: 'Cena',
    );

    final r = (await archivio.coppia.resoconto(DateTime(2026, 11, 20)))!;
    expect(r.speseCent, 14000);
    expect(r.speseMesePrimaCent, 5000);
    expect(r.perCategoria.map((c) => '${c.$1} ${c.$2}'), [
      'Alimentari 8000',
      'Pagate da uno di voi 4000',
      'Senza categoria 2000',
    ]);
    expect(r.messo, {utente: 104000, lei: 60000});
    expect(r.persone.first.quota, closeTo(0.6, 0.001));

    final avvisi = ArchivioAvvisi(archivio, oggi: () => DateTime(2026, 12, 3));
    final a = (await avvisi.resocontoCoppia())!;
    expect(a.titolo, 'Resoconto di coppia di novembre');
    expect(a.testo, contains('Avete speso 140,00'));
    expect(await ArchivioAvvisi(archivio, oggi: () => DateTime(2026, 12, 6)).resocontoCoppia(), isNull);
  });
  test('ricerche salvate: tutti i filtri tornano uguali, stesso nome sostituisce, eliminazione', () async {
    final filtri = ArchivioFiltri(archivio);
    expect(await filtri.salvati().first, isEmpty);
    final f = FiltroMovimenti(
      testo: 'benzina',
      dal: DateTime(2026, 1, 1),
      al: DateTime(2026, 12, 31),
      minimoCent: 1000,
      massimoCent: 20000,
      tipo: TipoCercato.uscite,
      accountId: 'conto',
      categoryId: 'cat',
      etichetta: 'Auto',
      soloConScontrino: true,
      soloDaCategorizzare: true,
    );
    await filtri.salva('Auto', f);
    await filtri.salva('Vuota', const FiltroMovimenti(tipo: TipoCercato.giroconti));
    var salvati = await filtri.salvati().first;
    expect(salvati.map((x) => x.nome), ['Auto', 'Vuota']);
    expect(jsonEncode(salvati.first.filtro.comeJson()), jsonEncode(f.comeJson()));
    expect(salvati.first.filtro.dal, DateTime(2026, 1, 1));
    expect(salvati.first.filtro.tipo, TipoCercato.uscite);
    expect(salvati.last.filtro.comeJson(), {'tipo': 'giroconti'});

    await filtri.salva(' auto ', const FiltroMovimenti(testo: 'gasolio'));
    salvati = await filtri.salvati().first;
    expect(salvati.map((x) => x.nome), ['Vuota', 'auto']);
    expect(salvati.last.filtro.testo, 'gasolio');
    await expectLater(filtri.salva('  ', f), throwsArgumentError);

    await filtri.elimina('Vuota');
    expect((await filtri.salvati().first).map((x) => x.nome), ['auto']);
  });
  test(
    'widget della Home: saldo dei conti, spesa del mese, prossima scadenza, importi nascosti col PIN',
    () async {
      final adesso = DateTime.now();
      final oggi = DateTime(adesso.year, adesso.month, adesso.day);
      final spazio = await spazioPersonale();
      final conto = await archivio.creaConto(
        spaceId: spazio,
        nome: 'Conto',
        tipo: 'corrente',
        saldoInizialeCent: 100000,
        dataSaldoIniziale: DateTime(oggi.year, oggi.month - 2, 1),
      );
      await archivio.creaConto(
        spaceId: spazio,
        nome: 'Casa',
        tipo: 'investimenti',
        saldoInizialeCent: 9000000,
      );
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 2500,
        data: oggi,
        descrizione: 'Spesa',
      );
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 10000,
        data: oggi,
        descrizione: 'Rimborso amico',
      );
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 1000,
        data: DateTime(oggi.year, oggi.month - 1, 10),
        descrizione: 'Il mese scorso',
      );
      final tra = oggi.add(const Duration(days: 9));
      await archivio.scadenze.salva(
        spaceId: spazio,
        tipo: 'abbonamento',
        nome: 'Streaming',
        importoCent: -1299,
        importoStimato: false,
        frequenza: Frequenza.mensile,
        inizio: tra,
        accountId: conto,
      );

      final d = await datiWidget(archivio, adesso: adesso);
      expect(d.nascosto, isFalse);
      expect(d.saldo, formattaEuro(100000 - 2500 + 10000 - 1000));
      expect(d.speso, 'Speso a ${nomeMese(oggi.month).toLowerCase()}: ${formattaEuro(2500)}');
      expect(d.scadenza, startsWith('Prossima: Streaming 12,99 € · ${tra.day} '));
      expect(d.aggiornato, startsWith('Aggiornato alle '));
      expect(eNuovoMovimento(Uri.parse('gestionefondi://nuovo')), isTrue);
      expect(eNuovoMovimento(null), isFalse);

      // si aggiorna da solo dopo una modifica
      final schermo = SchermoFinto();
      final aggiorna = AggiornaWidget(archivio, schermo: schermo, attesa: const Duration(milliseconds: 10))
        ..avvia();
      await schermo.prossimo();
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 500,
        data: oggi,
        descrizione: 'Caffè',
      );
      final dopo = await schermo.prossimo(dove: (x) => x.speso.endsWith(formattaEuro(3000)));
      expect(dopo.saldo, formattaEuro(100000 - 2500 + 10000 - 1000 - 500));

      // con il PIN gli importi non compaiono sulla Home
      await db.execute("INSERT INTO impostazioni (id, valore) VALUES ('blocco_pin', 'x')");
      final nascosto = await schermo.prossimo(dove: (x) => x.nascosto);
      expect(nascosto.saldo, isNot(contains('€')));
      expect(nascosto.speso, contains('PIN'));
      await aggiorna.ferma();
    },
  );

  test('errori di rete: un messaggio in italiano per ogni caso', () {
    expect(messaggioErrore(const SocketException('Failed host lookup: x.supabase.co')), testoOffline);
    expect(messaggioErrore(TimeoutException('x', const Duration(seconds: 30))), testoServerNonRisponde);
    expect(
      messaggioErrore(const FunctionsFetchException(details: SocketException('Connection refused'))),
      testoOffline,
    );
    expect(messaggioErrore(const FunctionException(status: 500)), testoErroreServer);
    expect(messaggioErrore(const FunctionException(status: 404)), contains('non è ancora pubblicata'));
    expect(
      messaggioErrore(const FunctionException(status: 409, details: {'errore': 'Consenso scaduto'})),
      'Consenso scaduto',
    );
    expect(tipoErrore(const FunctionException(status: 401)), TipoErrore.sessioneScaduta);
    expect(
      messaggioErrore(AuthRetryableFetchException(message: 'ClientException with SocketException: rete')),
      testoOffline,
    );
    expect(
      messaggioErrore(const AuthApiException('Invalid login credentials', statusCode: '400')),
      'Email o password non corretti.',
    );
    expect(
      messaggioErrore(
        const AuthApiException('Invalid Refresh Token: Refresh Token Not Found', statusCode: '400'),
      ),
      testoSessioneScaduta,
    );
    expect(
      messaggioErrore(
        const AuthApiException('For security purposes, you can only request this after 42 seconds.'),
      ),
      testoTroppeRichieste,
    );
    expect(
      messaggioErrore(const PostgrestException(message: 'JWT expired', code: 'PGRST301')),
      testoSessioneScaduta,
    );
    expect(
      messaggioErrore(const PostgrestException(message: 'denied', code: '42501')),
      'Operazione non permessa.',
    );
    expect(
      messaggioErrore(const PostgrestException(message: 'Invito non valido', code: 'P0001')),
      'Invito non valido',
    );
    expect(
      messaggioErrore(const StorageException('Object not found', statusCode: '404')),
      contains('non c\'è più'),
    );
    expect(messaggioErrore(StateError('nessuno spazio')), 'Bad state: nessuno spazio');
    expect(erroreTemporaneo(const SocketException('x')), isTrue);
    expect(erroreTemporaneo(const FunctionException(status: 503)), isTrue);
    expect(erroreTemporaneo(const AuthApiException('Invalid login credentials')), isFalse);
    expect(erroreDiRete(TimeoutException('x')), isTrue);
    expect(erroreDiRete(Exception('Connection timed out')), isTrue);
  });

  test('stato della sincronizzazione: senza rete non e\' un problema, un errore vero si\'', () {
    expect(
      descriviSincronizzazione(statoFinto(downloadError: const SocketException('Failed host lookup'))).$2,
      startsWith('Senza connessione'),
    );
    expect(
      descriviSincronizzazione(statoFinto(downloadError: const SocketException('x')), breve: true).$2,
      'Senza connessione',
    );
    expect(
      descriviSincronizzazione(statoFinto(uploadError: StateError('rotto'))).$2,
      startsWith('Problema di sincronizzazione'),
    );
    expect(descriviSincronizzazione(statoFinto(connected: true)).$2, 'Sincronizzato in tempo reale');
    expect(testoUscita(0), contains('già tutti sul server'));
    expect(testoUscita(1), contains('c\'è 1 modifica non ancora inviata'));
    expect(testoUscita(3), contains('ci sono 3 modifiche non ancora inviate'));
    expect(testoStrisciaOffline(1), 'Sei offline: 1 modifica in attesa, parte appena torna la rete');
    expect(testoStrisciaOffline(4), 'Sei offline: 4 modifiche in attesa, partono appena torna la rete');
  });

  test('modifiche in attesa: contate e osservate; un altro utente azzera il dispositivo', () async {
    final client = SupabaseClient(
      'http://localhost:54321',
      'chiave-di-prova',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final sinc = Sincronizzazione(db, client);
    expect(await sinc.modificheInAttesa(), 0);
    final conteggi = <int>[];
    final ascolto = sinc.osservaModificheInAttesa().listen(conteggi.add);
    final personale = await spazioPersonale();
    await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final inAttesa = await sinc.modificheInAttesa();
    expect(inAttesa, greaterThan(0));
    // il conteggio osservato segue la coda di invio
    expect(conteggi.last, inAttesa);
    await ascolto.cancel();

    // la stessa persona di prima: niente cambia
    await sinc.preparaPerUtente('utente-1');
    await sinc.preparaPerUtente('utente-1');
    expect(await db.getAll('SELECT id FROM accounts'), hasLength(1));
    expect(await sinc.modificheInAttesa(), inAttesa);
    // un'altra persona sullo stesso dispositivo: tutto azzerato, anche la coda
    await sinc.preparaPerUtente('utente-2');
    expect(await db.getAll('SELECT id FROM accounts'), isEmpty);
    expect(await sinc.modificheInAttesa(), 0);
    final r = await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', ['utente_dispositivo']);
    expect(r?['valore'], 'utente-2');
  });

  test('scontrini: l\'invio riprova da solo quando torna la rete', () async {
    final personale = await spazioPersonale();
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    final m = await archivio.creaMovimento(
      accountId: mio,
      entrata: false,
      importoCent: 1000,
      data: DateTime.now(),
      descrizione: 'Pizza',
    );
    final remoto = StorageFinto()..errore = const SocketException('rete assente');
    final scontrini = ArchivioScontrini(
      db,
      cartella: Directory('${cartella.path}/scontrini_rete'),
      remoto: remoto,
    );
    final stati = StreamController<SyncStatus>.broadcast();
    scontrini.riprovaQuandoTornaLaRete(stati.stream);
    await scontrini.aggiungi(
      spaceId: personale,
      transactionId: m,
      byte: Uint8List.fromList(List.filled(100, 1)),
      estensione: 'jpg',
    );
    await scontrini.invia();
    expect(await scontrini.inCoda().first, 1);
    expect(scontrini.errore.value, isNotNull);

    // la rete torna: l'invio riparte senza aspettare la prossima apertura
    remoto.errore = null;
    stati.add(statoFinto());
    stati.add(statoFinto(connected: true));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(await scontrini.inCoda().first, 0);
    expect(remoto.file, hasLength(1));
    expect(scontrini.errore.value, isNull);
    await scontrini.chiudi();
    await stati.close();
  });

  test('segnalazioni: in coda senza rete, inviate appena torna, doppioni ignorati', () async {
    addTearDown(Registro.azzera);
    Registro.azzera();
    Registro.errore('Qualcosa', StateError('rotto'));
    final scrittore = ScrittoreSegnalazioniFinto()..errore = const SocketException('rete assente');
    final segnalazioni = ArchivioSegnalazioni(db, scrittore: scrittore, versione: 94);
    final stati = StreamController<SyncStatus>.broadcast();
    segnalazioni.riprovaQuandoTornaLaRete(stati.stream);

    await expectLater(segnalazioni.invia(testo: '   '), throwsArgumentError);
    final esito = await segnalazioni.invia(testo: 'Il grafico resta vuoto', atteso: 'Le colonne del mese');
    expect(esito, EsitoSegnalazione.inCoda);
    expect(await segnalazioni.inCoda().first, 1);
    expect(segnalazioni.errore.value, testoOffline);
    expect(scrittore.righe, isEmpty);
    // senza rete: un avviso nel registro, non un errore
    expect(Registro.erroriRecenti(), 1);

    // la rete torna: parte da sola, con registro, versione e sistema
    scrittore.errore = null;
    stati.add(statoFinto(connected: true));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(await segnalazioni.inCoda().first, 0);
    expect(scrittore.righe, hasLength(1));
    final riga = scrittore.righe.single;
    expect(riga['testo'], 'Il grafico resta vuoto');
    expect(riga['atteso'], 'Le colonne del mese');
    expect(riga['versione'], 94);
    expect(riga['sistema'], ArchivioSegnalazioni.sistema);
    expect(riga['registro'], contains('ERRORE: Qualcosa'));
    expect(riga['id'], isNotEmpty);
    expect(segnalazioni.errore.value, isNull);

    // senza registro e gia' arrivata (chiave doppia): si toglie dalla coda senza rumore
    scrittore.errore = const PostgrestException(message: 'duplicate key', code: '23505');
    expect(await segnalazioni.invia(testo: 'Seconda', conRegistro: false), EsitoSegnalazione.inviata);
    expect(await segnalazioni.inCoda().first, 0);
    // rifiutata per sempre (testo non valido): esce dalla coda e finisce nel registro
    scrittore.errore = const PostgrestException(message: 'check violation', code: '23514');
    expect(await segnalazioni.invia(testo: 'Terza'), EsitoSegnalazione.inviata);
    expect(await segnalazioni.inCoda().first, 0);
    expect(Registro.voci.first.messaggio, 'Segnalazione rifiutata dal server');
    // tabella non ancora creata sul server (SQL da eseguire): resta in coda senza riempire il registro
    final erroriPrima = Registro.erroriRecenti();
    scrittore.errore = const PostgrestException(message: 'Could not find the table', code: 'PGRST205');
    expect(await segnalazioni.invia(testo: 'Quarta', conRegistro: false), EsitoSegnalazione.inCoda);
    expect(await segnalazioni.inCoda().first, 1);
    expect(segnalazioni.errore.value, testoServerNonPronto);
    expect(Registro.erroriRecenti(), erroriPrima);
    // sessione da rinnovare: idem
    scrittore.errore = const AuthException('JWT expired', statusCode: '401');
    expect(await segnalazioni.spedisci(), isFalse);
    expect(await segnalazioni.inCoda().first, 1);
    // il server e' pronto: parte da sola alla prossima occasione
    scrittore.errore = null;
    expect(await segnalazioni.spedisci(), isTrue);
    expect(await segnalazioni.inCoda().first, 0);
    expect(scrittore.righe.last['testo'], 'Quarta');

    final testo = ArchivioSegnalazioni.testoDaCopiare(testo: 'Non salva', atteso: 'Salvare', versione: 94);
    expect(testo, startsWith('Segnalazione da Gestione Fondi versione 94'));
    expect(testo, contains('Cosa è successo:\nNon salva'));
    expect(testo, contains('Cosa mi aspettavo:\nSalvare'));
    expect(testo, contains('--- Registro degli errori ---'));
    await segnalazioni.chiudi();
    await stati.close();
  });

  test('registro degli errori: senza internet un solo avviso, non un errore a ogni tentativo', () {
    addTearDown(Registro.azzera);
    Registro.azzera();
    for (var i = 0; i < 40; i++) {
      Registro.errore(
        'Errore imprevisto',
        const SocketException("Failed host lookup: 'esempio.supabase.co'"),
        StackTrace.current,
      );
      Registro.errore(
        'Aggiornamento dalla banca non riuscito',
        Exception('ClientException: Connection refused'),
      );
    }
    expect(Registro.voci.map((v) => (v.messaggio, v.grave)), [
      ('Senza connessione: Errore imprevisto', false),
    ]);
    expect(Registro.erroriRecenti(), 0);
    expect(erroreDiRete(StateError('Bad state: nessuno spazio')), isFalse);
    // gli errori veri restano errori
    Registro.errore('Errore imprevisto', StateError('qualcosa si e\' rotto'));
    expect(Registro.erroriRecenti(), 1);
  });

  test(
    'registro degli errori: righe salvate su file, riletta all\'avvio, rapporto, limite e svuota',
    () async {
      final cartella = await Directory.systemTemp.createTemp('registro');
      addTearDown(() async {
        Registro.azzera();
        await cartella.delete(recursive: true);
      });
      Registro.azzera();
      await Registro.avvia(cartella);
      expect(Registro.voci, isEmpty);
      Registro.avviso('Biometria non disponibile');
      Registro.errore('Aggiornamento dalla banca non riuscito', Exception('timeout'), StackTrace.current);
      expect(Registro.voci.map((v) => v.messaggio), [
        'Aggiornamento dalla banca non riuscito',
        'Biometria non disponibile',
      ]);
      expect(Registro.voci.first.dettagli, contains('timeout'));
      expect(Registro.erroriRecenti(), 1);
      expect(Registro.erroriRecenti(adesso: DateTime.now().add(const Duration(days: 8))), 0);

      final testo = Registro.rapporto(versione: 38);
      expect(testo, startsWith('Gestione Fondi versione 38'));
      expect(testo, contains('ERRORE: Aggiornamento dalla banca non riuscito'));
      expect(testo, contains('avviso: Biometria non disponibile'));

      // riaperta l'app, le righe ci sono ancora
      Registro.azzera();
      await Registro.avvia(cartella);
      expect(Registro.voci, hasLength(2));

      // il file non cresce oltre il doppio del massimo
      for (var i = 0; i < Registro.massimo * 2 + 5; i++) {
        Registro.avviso('riga $i');
      }
      expect(Registro.voci, hasLength(Registro.massimo));
      final file = File('${cartella.path}${Platform.pathSeparator}registro_errori.jsonl');
      expect(file.readAsLinesSync().length, lessThanOrEqualTo(Registro.massimo * 2));
      expect(Registro.voci.first.messaggio, 'riga ${Registro.massimo * 2 + 4}');

      await Registro.svuota();
      expect(Registro.voci, isEmpty);
      expect(file.existsSync(), isFalse);
    },
  );

  test('backup automatico: ogni settimana in una cartella, tiene gli ultimi 8', () async {
    final spazio = await spazioPersonale();
    await archivio.creaConto(spaceId: spazio, nome: 'Conto', tipo: 'corrente');
    var adesso = DateTime(2026, 1, 1, 9);
    final auto = BackupAutomatico(ArchivioBackup(archivio), adesso: () => adesso);
    expect(await auto.forse(), isNull); // spento
    final dir = Directory('${cartella.path}/backup automatici');
    await auto.imposta(cartella: dir.path);
    final primo = await auto.forse();
    expect(primo, endsWith('GestioneFondi_backup_2026-01-01_0900.zip'));
    final backup = ArchivioBackup(archivio)
        .leggi(await File(primo!).readAsBytes(), decomprimi: ZLibDecoder(raw: true).convert);
    expect(backup.righe('accounts'), hasLength(1));
    expect((await auto.impostazioni()).ultimo, adesso);

    adesso = DateTime(2026, 1, 5, 9);
    expect(await auto.forse(), isNull); // non ancora una settimana
    expect(await auto.forse(forza: true), isNotNull);
    for (var i = 1; i <= 10; i++) {
      adesso = DateTime(2026, 1, 5 + 7 * i, 9);
      expect(await auto.forse(), isNotNull);
    }
    final rimasti = await auto.elenco();
    expect(rimasti, hasLength(8));
    expect(rimasti.first.path, endsWith('2026-03-16_0900.zip'));
    // nessun file a metà
    expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.tmp')), isEmpty);

    await auto.imposta(cartella: null);
    expect((await auto.impostazioni()).attivo, isFalse);
  });

  test('spese previste una volta sola e quanto mettere da parte per le spese annuali', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    final risparmi = await archivio.creaConto(
      spaceId: personale,
      nome: 'Risparmi',
      tipo: 'corrente',
      saldoInizialeCent: 5000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    final oggi = DateTime(2026, 12, 8);
    final scadenze = ArchivioScadenze(db, utenteId: () => utente, oggi: () => oggi);
    final giorno = DateTime(2027, 6, 8);
    await scadenze.salva(
      spaceId: personale,
      tipo: 'altro',
      nome: 'Vacanza',
      importoCent: -120000,
      importoStimato: true,
      frequenza: Frequenza(UnitaFrequenza.anno, giorno: giorno.day, mese: giorno.month),
      inizio: giorno,
      fine: giorno,
      accountId: conto,
    );
    await scadenze.salva(
      spaceId: personale,
      tipo: 'tassa',
      nome: 'Bollo',
      importoCent: -24000,
      importoStimato: false,
      frequenza: Frequenza.annuale,
      inizio: DateTime(2027, 7, 1),
      accountId: conto,
    );
    await scadenze.salva(
      spaceId: personale,
      tipo: 'abbonamento',
      nome: 'Streaming',
      importoCent: -1299,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: conto,
    );
    final elenco = await scadenze.elenco();
    final vacanza = elenco.firstWhere((s) => s.nome == 'Vacanza');
    expect(vacanza.unaTantum, isTrue);
    expect(vacanza.fine, giorno);
    expect(vacanza.mensileCent, 0);
    expect(vacanza.descrizioneFrequenza, 'Una volta sola: 8 giugno 2027');
    expect(vacanza.stato.prossima, giorno);
    expect(vacanza.creata, isNotNull);
    expect(elenco.firstWhere((s) => s.nome == 'Bollo').unaTantum, isFalse);
    expect(elenco.firstWhere((s) => s.nome == 'Bollo').mensileCent, -2000);

    // non e' un abbonamento ne' una spesa fissa
    final controllo = await archivio.controlloAbbonamenti(oggi: () => oggi).first;
    expect(controllo.fisse.map((v) => v.nome), isNot(contains('Vacanza')));
    expect(controllo.abbonamenti.map((v) => v.nome), isNot(contains('Vacanza')));

    // tornare a una scadenza ricorrente toglie la fine
    final (_, _) = await scadenze.salva(
      id: vacanza.id,
      spaceId: personale,
      tipo: 'altro',
      nome: 'Vacanza',
      importoCent: -120000,
      importoStimato: true,
      frequenza: Frequenza.annuale,
      inizio: giorno,
      accountId: conto,
    );
    expect((await scadenze.elenco()).firstWhere((s) => s.nome == 'Vacanza').unaTantum, isFalse);
    await scadenze.salva(
      id: vacanza.id,
      spaceId: personale,
      tipo: 'altro',
      nome: 'Vacanza',
      importoCent: -120000,
      importoStimato: true,
      frequenza: Frequenza.annuale,
      inizio: giorno,
      fine: giorno,
      accountId: conto,
    );

    final accantonamenti = ArchivioAccantonamenti(archivio, oggi: () => oggi);
    final a = accantonamenti.calcola(await scadenze.elenco());
    expect(a.voci.map((v) => v.spesa.nome), ['Vacanza', 'Bollo']);
    expect(a.voci.first.quotaMensileCent, 20000); // 6 mesi
    expect(a.voci.first.daAvereCent, 0);
    expect(a.voci.last.quotaMensileCent, 2000);
    // dal 1 luglio all'8 dicembre: 160 giorni su 365
    expect(a.voci.last.daAvereCent, (24000 * 160 / 365).round());
    expect(a.mensileCent, 22000);
    expect(a.mancanteCent(5000), a.daAvereCent - 5000);

    expect(await accantonamenti.conto(), isNull);
    await accantonamenti.scegliConto(risparmi);
    expect(await accantonamenti.conto(), risparmi);
    await accantonamenti.scegliConto(null);
    expect(await accantonamenti.conto(), isNull);
  });

  test('riepilogo della settimana: spese, settimana prima, categorie, budget, scadenze in arrivo', () async {
    await db.writeTransaction((tx) async {
      for (final (id, parent, livello, nome) in [
        ('c1', null, 1, 'Alimentari'),
        ('c1a', 'c1', 2, 'Supermercato'),
        ('c2', null, 1, 'Trasporti'),
      ]) {
        await tx.execute(
          'INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, ?, ?, ?, ?)',
          [id, parent, livello, 'spesa', nome],
        );
      }
    });
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 11, 1),
    );
    Future<void> spesa(DateTime d, int cent, String categoria) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: d,
      descrizione: 'Spesa',
      categoryId: categoria,
    );
    // settimana dal 7 al 13 dicembre 2026; quella prima dal 30 novembre
    await spesa(DateTime(2026, 12, 7), 6000, 'c1a');
    await spesa(DateTime(2026, 12, 9), 4000, 'c1');
    await spesa(DateTime(2026, 12, 12), 2500, 'c2');
    await spesa(DateTime(2026, 12, 2), 10000, 'c2');
    await spesa(DateTime(2026, 12, 14), 99900, 'c2'); // settimana dopo: non conta
    await archivio.creaMovimento(
      accountId: conto,
      entrata: true,
      importoCent: 150000,
      data: DateTime(2026, 12, 10),
      descrizione: 'Stipendio',
    );
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -65000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 12, 15),
      accountId: conto,
    );

    final domenicaMattina = ArchivioAvvisi(archivio, oggi: () => DateTime(2026, 12, 13, 10));
    expect(await domenicaMattina.riepilogoSettimana(), isNull);

    final avvisi = ArchivioAvvisi(archivio, oggi: () => DateTime(2026, 12, 13, 19));
    final dati = await avvisi.datiSettimana(DateTime(2026, 12, 7));
    expect(dati.spesoCent, 12500);
    expect(dati.spesoPrimaCent, 10000);
    expect(dati.entrateCent, 150000);
    expect(dati.categorie, [('Alimentari', 10000), ('Trasporti', 2500)]);
    expect(dati.prossime, [('Affitto', DateTime(2026, 12, 15), 65000)]);

    final a = (await avvisi.riepilogoSettimana())!;
    expect(a.chiave, 'settimana:2026-12-07');
    expect(a.titolo, 'La tua settimana: ${formattaEuro(12500)} di spese');
    expect(a.testo, contains('+25% sulla settimana prima'));
    expect(a.testo, contains('Affitto ${formattaEuro(65000)} martedì'));
    // il lunedi' mattina e' ancora quella settimana
    final lunedi = ArchivioAvvisi(archivio, oggi: () => DateTime(2026, 12, 14, 8));
    expect((await lunedi.riepilogoSettimana())!.chiave, 'settimana:2026-12-07');

    // si puo' spegnere
    await avvisi.impostaSoglie(const SoglieAvvisi(riepilogoSettimana: false));
    expect((await avvisi.soglie()).riepilogoSettimana, isFalse);
  });

  test(
    'spese di coppia automatiche: regole per categoria, scadenza e testo, una volta per movimento',
    () async {
      const lei = '22222222-2222-2222-2222-222222222222';
      final personale = await spazioPersonale();
      final coppia = await archivio.creaSpazioCondiviso('Coppia');
      await db.execute(
        "INSERT INTO space_members (id, space_id, user_id, ruolo, created_at) VALUES "
        "('m1', ?, ?, 'owner', '2026-12-01'), ('m2', ?, ?, 'owner', '2026-12-02')",
        [coppia, utente, coppia, lei],
      );
      await db.writeTransaction((tx) async {
        for (final (id, parent, livello, nome) in [
          ('casa', null, 1, 'Casa'),
          ('affitto', 'casa', 2, 'Affitto'),
          ('svago', null, 1, 'Svago'),
        ]) {
          await tx.execute(
            "INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, ?, ?, 'spesa', ?)",
            [id, parent, livello, nome],
          );
        }
      });
      final mio = await archivio.creaConto(spaceId: personale, nome: 'Personale', tipo: 'corrente');
      final comune = await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
      Future<String> spesa(String conto, DateTime d, int cent, String descrizione, [String? categoria]) =>
          archivio.creaMovimento(
            accountId: conto,
            entrata: false,
            importoCent: cent,
            data: d,
            descrizione: descrizione,
            categoryId: categoria,
          );
      final affitto = await spesa(mio, DateTime(2026, 12, 1), 65000, 'Bonifico proprietario', 'affitto');
      final vecchio = await spesa(mio, DateTime(2026, 11, 1), 65000, 'Bonifico proprietario', 'affitto');
      final cinema = await spesa(mio, DateTime(2026, 12, 2), 2000, 'Cinema', 'svago');
      final supermercato = await spesa(mio, DateTime(2026, 12, 3), 8540, 'ESSELUNGA MILANO');
      await spesa(comune, DateTime(2026, 12, 3), 5000, 'Esselunga'); // gia' del conto comune
      final enel = await spesa(mio, DateTime(2026, 12, 4), 9000, 'Enel Energia');
      final (luce, _) = await archivio.scadenze.salva(
        spaceId: personale,
        tipo: 'bolletta',
        nome: 'Luce',
        importoCent: -9000,
        importoStimato: true,
        frequenza: Frequenza.bimestrale,
        inizio: DateTime(2027, 2, 4),
        accountId: mio,
        testo: 'enel energia',
      );
      expect(await archivio.coppia.applicaRegole(), 0); // nessuna regola

      await archivio.coppia.salvaRegola(
        spaceId: coppia,
        nome: 'Casa',
        categoryId: 'casa',
        dal: DateTime(2026, 12, 1),
      );
      await archivio.coppia.salvaRegola(
        spaceId: coppia,
        nome: 'Luce',
        recurrenceId: luce,
        dal: DateTime(2026, 12, 1),
      );
      await archivio.coppia.salvaRegola(
        spaceId: coppia,
        nome: 'Esselunga',
        testo: 'esselunga',
        dal: DateTime(2026, 12, 1),
      );
      // le regole di coppia non sono regole di categorizzazione
      expect(await archivio.regole(), isEmpty);
      expect((await archivio.coppia.regole()).map((r) => r.id), hasLength(3));

      expect(await archivio.coppia.applicaRegole(), 3);
      final voci = await db.getAll(
        'SELECT transaction_id, tipo, user_id, importo_cent, space_id FROM split_entries WHERE deleted_at IS NULL',
      );
      expect({for (final v in voci) v['transaction_id']}, {affitto, supermercato, enel});
      expect(
        voci.every(
          (v) => v['tipo'] == 'spesa_condivisa' && v['user_id'] == utente && v['space_id'] == coppia,
        ),
        isTrue,
      );
      expect({for (final v in voci) v['transaction_id']: v['importo_cent']}[affitto], 65000);
      expect(voci.map((v) => v['transaction_id']), isNot(contains(vecchio)));
      expect(voci.map((v) => v['transaction_id']), isNot(contains(cinema)));

      // contano nel bilancio di coppia
      final dati = (await archivio.coppia.calcola())!;
      expect(dati.bilancio.messoDa(utente), 65000 + 8540 + 9000);

      // una voce tolta a mano non torna
      final idAffitto = (await db.get('SELECT id FROM split_entries WHERE transaction_id = ?', [
        affitto,
      ]))['id'];
      await archivio.coppia.eliminaVoce(idAffitto as String);
      expect(await archivio.coppia.applicaRegole(), 0);

      // una regola tolta non segna piu' nulla
      final regolaCasa = (await archivio.coppia.regole()).firstWhere((r) => r.categoryId == 'casa');
      await archivio.coppia.eliminaRegola(regolaCasa.id);
      await spesa(mio, DateTime(2026, 12, 6), 1000, 'Ferramenta', 'casa');
      expect(await archivio.coppia.applicaRegole(), 0);

      // si applica da sola quando arrivano movimenti
      final divisione = DivisioneAutomatica(archivio, attesa: const Duration(milliseconds: 10))..avvia();
      final nuova = await spesa(mio, DateTime(2026, 12, 7), 4200, 'Esselunga Roma');
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final fatto = await db.getOptional('SELECT 1 FROM split_entries WHERE transaction_id = ?', [nuova]);
        if (fatto != null) break;
      }
      divisione.ferma();
      expect(
        await db.getOptional('SELECT 1 FROM split_entries WHERE transaction_id = ?', [nuova]),
        isNotNull,
      );
    },
  );

  test('salute finanziaria: dai movimenti, conti e prestiti', () async {
    final personale = await spazioPersonale();
    final adesso = DateTime.now();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 300000,
      dataSaldoIniziale: DateTime(adesso.year, adesso.month - 4),
    );
    await archivio.creaConto(
      spaceId: personale,
      nome: 'Prestito auto',
      tipo: 'prestito',
      saldoInizialeCent: -600000,
    );
    for (var i = 1; i <= 3; i++) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(adesso.year, adesso.month - i, 27),
        descrizione: 'Stipendio',
      );
      // il giorno 3: dal 4 in poi il primo mese conterebbe come cominciato a meta'
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 150000,
        data: DateTime(adesso.year, adesso.month - i, 3),
        descrizione: 'Spese',
      );
    }
    final s = await archivio.consigli.salute();
    expect(s.datiSufficienti, isTrue);
    expect(s.mesiAnalizzati, 3);
    expect(s.entrateMensiliCent, 200000);
    expect(s.usciteMensiliCent, 150000);
    final perChiave = {for (final i in s.indicatori) i.chiave: i};
    expect(perChiave['risparmio']!.valore, '25%');
    // 300000 + 3 * 50000 = 450000 sul conto, 3 mesi di spese
    expect(s.fondo.liquidiCent, 450000);
    expect(s.fondo.mesiCoperti, 3);
    expect(perChiave['debiti']!.valore, formattaEuro(600000));
    expect(perChiave['debiti']!.livello, LivelloSalute.discreto);
  });

  test('soldi messi da parte: fuori dalle uscite ovunque, dentro il risparmio', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    for (final (chiave, parent, livello, conta) in [
      ('spesa.risparmio', null, 1, 0),
      ('spesa.risparmio.accantonamenti', 'spesa.risparmio', 2, 0),
      ('spesa.risparmio.accantonamenti.salvadanaio_revolut', 'spesa.risparmio.accantonamenti', 3, 0),
      ('spesa.altro', null, 1, 1),
      ('spesa.altro.varie', 'spesa.altro', 2, 1),
      ('spesa.altro.varie.rettifica_saldo', 'spesa.altro.varie', 3, 0),
      ('spesa.svago', null, 1, 1),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, conta_come_spesa) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          'spesa',
          chiave,
          chiave,
          conta,
        ],
      );
    }
    final adesso = DateTime.now();
    final mese = DateTime(adesso.year, adesso.month);
    Future<void> uscita(int cent, String chiave) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: mese,
      descrizione: chiave,
      categoryId: idCategoria(chiave),
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: true,
      importoCent: 200000,
      data: mese,
      descrizione: 'Stipendio',
    );
    await uscita(50000, 'spesa.risparmio.accantonamenti.salvadanaio_revolut');
    await uscita(30000, 'spesa.svago');
    await uscita(1000, 'spesa.altro.varie.rettifica_saldo');

    final t = await archivio.totaliMese(mese).first;
    expect(t.entrateCent, 200000);
    expect(t.usciteCent, 30000);
    expect(t.accantonatoCent, 50000);
    expect(t.risparmioCent, 170000);
    final andamento = await archivio.andamento(oggi: adesso).first;
    expect(andamento.last.$2.usciteCent, 30000);
    expect(andamento.last.$2.accantonatoCent, 50000);
    final analisi = await archivio.analisi(da: mese, a: mese).first;
    expect(analisi.totali[chiaveMese(mese)]!.usciteCent, 30000);
    expect(analisi.totali[chiaveMese(mese)]!.accantonatoCent, 50000);
    final widget = await datiWidget(archivio, adesso: adesso);
    expect(widget.speso, contains(formattaEuro(30000)));
  });

  test('ISEE e bollo: giacenza media, saldo al 31 dicembre, bollo per banca, interessi', () async {
    final personale = await spazioPersonale();
    final corrente = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 400000,
      dataSaldoIniziale: DateTime(2025, 1, 1),
    );
    await db.execute("UPDATE accounts SET istituto = 'Revolut' WHERE id = ?", [corrente]);
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Conto deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 1000000,
      dataSaldoIniziale: DateTime(2025, 1, 1),
    );
    await archivio.creaConto(spaceId: personale, nome: 'Contanti', tipo: 'contanti', saldoInizialeCent: 5000);
    // dal 1° luglio 2025 4.000 € in piu' sul corrente: media sopra i 5.000 €
    await archivio.creaMovimento(
      accountId: corrente,
      entrata: true,
      importoCent: 400000,
      data: DateTime(2025, 7, 1),
      descrizione: 'Bonifico',
    );
    await archivio.creaMovimento(
      accountId: deposito,
      entrata: true,
      importoCent: 5000,
      data: DateTime(2025, 12, 31),
      descrizione: 'Interessi maturati',
    );
    final giacenze = ArchivioGiacenze(archivio, oggi: () => DateTime(2026, 12, 9));
    final d = await giacenze.calcola(2025);
    expect(d.conti.map((c) => c.nome), unorderedEquals(['Revolut', 'Conto deposito'])); // niente contanti
    final r = d.conti.firstWhere((c) => c.id == corrente);
    expect(r.giacenza.completa, isTrue);
    expect(r.giacenza.saldoFineCent, 800000);
    expect(r.giacenza.giacenzaMediaCent, ((181 * 400000 + 184 * 800000) / 365).round());
    final bolloRevolut = d.bolli.firstWhere((b) => !b.proporzionale);
    expect(bolloRevolut.bolloCent, 3420);
    final bolloDep = d.bolli.firstWhere((b) => b.proporzionale);
    expect(bolloDep.bolloCent, 2000); // 0,20% di 10.000 €
    expect(d.bolloCent, 5420);
    final dep = d.conti.firstWhere((c) => c.id == deposito);
    expect(dep.interessiCent, 5000);
    expect(dep.tassoRicevuto, closeTo(0.5, 0.01));
    expect(d.anni, [2026, 2025]);

    await giacenze.impostaTasso(deposito, 2.5);
    final conTasso = (await giacenze.calcola(2026)).conti.firstWhere((c) => c.id == deposito);
    expect(conTasso.tassoLordo, 2.5);
    await giacenze.impostaTasso(deposito, null);
    expect((await giacenze.calcola(2026)).conti.firstWhere((c) => c.id == deposito).tassoLordo, isNull);

    // il conto deposito Revolut e' un sottoconto del corrente: niente 0,20%, conta con lui per i 34,20 €
    await db.execute('UPDATE accounts SET conto_padre_id = ? WHERE id = ?', [corrente, deposito]);
    final insieme = await giacenze.calcola(2025);
    expect(insieme.bolli.single.proporzionale, isFalse);
    expect(insieme.bolli.single.banca, 'Revolut');
    expect(insieme.bolli.single.conti, unorderedEquals(['Revolut', 'Conto deposito']));
    expect(insieme.bolloCent, 3420);
    expect(insieme.conti.firstWhere((c) => c.id == deposito).bolloProporzionale, isFalse);
  });

  test(
    'saldo disponibile senza deposito e salvadanai; fondo di emergenza senza i salvadanai degli obiettivi',
    () async {
      final personale = await spazioPersonale();
      final adesso = DateTime(2026, 12, 8, 10);
      Future<String> conto(String nome, String tipo, int cent) => archivio.creaConto(
        spaceId: personale,
        nome: nome,
        tipo: tipo,
        saldoInizialeCent: cent,
        dataSaldoIniziale: DateTime(2026, 12, 1),
      );
      await conto('Revolut', 'corrente', 150000);
      await conto('Deposito', 'risparmio', 1000000);
      final vacanze = await conto('Vacanze', 'salvadanaio', 80000);
      final imprevisti = await conto('Imprevisti', 'salvadanaio', 50000);
      await archivio.piani.salvaObiettivo(
        spaceId: personale,
        nome: 'Vacanze estive',
        importoCent: 200000,
        accountId: vacanze,
      );
      await archivio.piani.salvaObiettivo(
        spaceId: personale,
        nome: 'Fondo emergenza',
        importoCent: 300000,
        accountId: imprevisti,
      );

      // A: il disponibile e la previsione contano solo i conti di tutti i giorni
      expect(contoSpendibile('corrente'), isTrue);
      expect(contoSpendibile('risparmio'), isFalse);
      expect(contoSpendibile('salvadanaio'), isFalse);
      expect(contoSpendibile('investimenti'), isFalse);
      expect((await datiWidget(archivio, adesso: adesso)).saldo, formattaEuro(150000));
      final previsione = (await ArchivioPrevisione(
        archivio,
        orologio: () => adesso,
      ).calcola()).first.previsione;
      expect(previsione.saldoOggiCent, 150000);

      // B: il salvadanaio delle vacanze e' per l'obiettivo, quello degli imprevisti e' fondo
      expect(await contiPerObiettivi(archivio), {vacanze});
      final (piano, _) = await ArchivioPianoRisparmio(archivio, oggi: () => adesso).leggiDati();
      expect(piano.liquidiCent, 150000 + 1000000 + 50000);
      final consigli = await ArchivioConsigli(archivio, oggi: () => adesso).leggiDati();
      expect(consigli.saldoCorrentiCent, 150000);
      expect(consigli.saldoRisparmiCent, 1000000 + 50000);
    },
  );

  test('conto deposito: andamento del saldo, previsione a un anno e interessi mese per mese', () async {
    final personale = await spazioPersonale();
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 1000000,
      dataSaldoIniziale: DateTime(2026, 11, 20),
    );
    await archivio.creaMovimento(
      accountId: deposito,
      entrata: true,
      importoCent: 100000,
      data: DateTime(2026, 12, 5),
      descrizione: 'Versamento',
    );
    final interessi = ArchivioInteressiDeposito(archivio, oggi: () => DateTime(2026, 12, 20, 15));

    // senza interessi: solo il saldo fino a oggi
    var a = (await interessi.andamento(deposito))!;
    expect(a.impostazioni, isNull);
    expect(a.giorni.first, DateTime(2026, 11, 20));
    expect(a.giorni.last, DateTime(2026, 12, 20));
    expect(a.saldi.first, 1000000);
    expect(a.saldi[a.giorni.indexOf(DateTime(2026, 12, 4))], 1000000);
    expect(a.saldi[a.giorni.indexOf(DateTime(2026, 12, 5))], 1100000);
    expect(a.saldoCent, 1100000);
    expect(a.previsti, isEmpty);
    expect(a.mesi, isEmpty);
    expect(a.nettiInUnAnnoCent, isNull);

    // come Revolut, piano Metal
    await interessi.salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
    a = (await interessi.andamento(deposito))!;
    final registrati = {
      for (final r in await db.getAll(
        "SELECT data, importo_cent FROM transactions WHERE account_id = ? AND tipo = 'entrata' "
        "AND deleted_at IS NULL AND descrizione LIKE 'Interessi di%'",
        [deposito],
      ))
        (r['data'] as String).substring(0, 7): r['importo_cent'] as int,
    };
    expect(registrati.keys, {'2026-11', '2026-12'});
    expect([for (final m in a.mesi) m.mese], [DateTime(2026, 11), DateTime(2026, 12)]);
    expect([for (final m in a.mesi) m.nettiCent], [registrati['2026-11'], registrati['2026-12']]);
    for (final m in a.mesi) {
      expect(m.ritenutaCent, (m.lordiCent! * 0.26).floor());
    }
    expect(a.saldoCent, 1100000 + registrati['2026-11']! + registrati['2026-12']!);
    expect(a.nettiAnnoCent, registrati['2026-11']! + registrati['2026-12']!);
    expect(a.giorni, hasLength(31 + 365));
    expect(a.saldi[30], a.saldoCent);
    expect(a.saldi[31], isNull);
    expect(a.previsti[29], isNull);
    expect(a.previsti[30], a.saldoCent);
    expect(a.giorni.last, DateTime(2027, 12, 20));
    // 11.000 € al 2,50% lordo, al netto del 26%: circa 203,50 € in un anno
    expect(a.nettiInUnAnnoCent, inInclusiveRange(20350, 20600));
    expect(a.previsti.last, a.saldoCent + a.nettiInUnAnnoCent!);

    // un salvadanaio senza interessi: niente previsione
    final salvadanaio = await archivio.creaConto(
      spaceId: personale,
      nome: 'Vacanze',
      tipo: 'salvadanaio',
      saldoInizialeCent: 5000,
      dataSaldoIniziale: DateTime(2026, 12, 20),
    );
    a = (await interessi.andamento(salvadanaio))!;
    expect(a.giorni, [DateTime(2026, 12, 20)]);
    expect(a.previsti, isEmpty);
    expect(await interessi.andamento('nessuno'), isNull);
  });

  test('conto deposito: dal saldo vero si capisce se Revolut ha cambiato il tasso', () async {
    final personale = await spazioPersonale();
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 1000000,
      dataSaldoIniziale: DateTime(2026, 11, 1),
    );
    final interessi = ArchivioInteressiDeposito(archivio, oggi: () => DateTime(2026, 12, 10, 12));
    final al = DateTime(2026, 12, 10);
    expect(
      await interessi.verifica(deposito, saldoBancaCent: 1000000, al: al),
      isNull,
      reason: 'senza interessi calcolati non c\'e\' nulla da controllare',
    );
    await interessi.salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
    int netti(double tasso, {DateTime? fino}) => calcolaInteressiDeposito(
      dal: DateTime(2026, 11, 1),
      saldoInizialeCent: 1000000,
      movimenti: const {},
      scaglioni: [Scaglione(null, tasso)],
      oggi: fino ?? al,
    ).fold(0, (t, m) => t + m.nettiCent);

    // la banca ha dato il 2,50%: tutto torna
    var v = (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.5), al: al))!;
    expect(v.esito, EsitoTasso.inLinea);
    expect(v.dal, DateTime(2026, 11, 1));
    expect(v.giorni, 39);
    expect(v.interessiCalcolatiCent, netti(2.5));
    expect(v.differenzaCent, 0);

    // ha dato il 2,25%: l'app lo riconosce dal saldo
    v = (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.25), al: al))!;
    expect(v.esito, EsitoTasso.tassoDiverso);
    expect(v.tassoLordo, 2.5);
    expect(v.tassoStimato, 2.25);
    expect(v.interessiVeriCent, netti(2.25));

    // 500 € in piu' non sono il tasso: manca un movimento
    expect(
      (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.5) + 50000, al: al))!.esito,
      EsitoTasso.nonSpiegabile,
    );

    // si usa il 2,25% dal primo novembre: gli interessi registrati si ricalcolano
    await interessi.cambiaTasso(deposito, dal: v.dal, tasso: 2.25);
    final imp = (await interessi.impostazioni(deposito))!;
    expect([for (final c in imp.cambi) (c.dal, c.tassoLordo)], [(DateTime(2026, 11, 1), 2.25)]);
    expect(imp.descrizione(cointestato: false), 'Metal, 2,25% lordo dal 1/11/2026');
    expect(ImpostazioniInteressi.daTesto(imp.comeTesto())!.cambi.single.dal, DateTime(2026, 11, 1));
    final registrati =
        (await db.get(
              "SELECT SUM(importo_cent) AS t FROM transactions WHERE account_id = ? AND tipo = 'entrata' "
              'AND deleted_at IS NULL',
              [deposito],
            ))['t']
            as int;
    expect(registrati, netti(2.25));
    expect(
      (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.25), al: al))!.esito,
      EsitoTasso.inLinea,
    );
    // un secondo cambio dallo stesso giorno sostituisce il primo
    expect(imp.conCambio(DateTime(2026, 11, 1), 2.0).cambi.map((c) => c.tassoLordo), [2.0]);

    // dopo un allineamento il controllo riparte da quel giorno
    await archivio.aggiornaValore(
      deposito,
      valoreCent: 1000000 + netti(2.25) + 7,
      data: al,
      descrizione: ArchivioInteressiDeposito.descrizioneAllineamento,
    );
    v = (await interessi.verifica(deposito, saldoBancaCent: 1000000 + netti(2.25) + 7, al: al))!;
    expect(v.dal, al);
    expect(v.giorni, 0);
    expect(v.esito, EsitoTasso.inLinea);
    v = (await interessi.verifica(deposito, saldoBancaCent: 1000000, al: DateTime(2026, 12, 30)))!;
    expect(v.dal, al);
    expect(v.giorni, 20);
  });

  test('riepilogo del mese: entrate, spese col mese prima, messi da parte, interessi e categorie', () async {
    await db.writeTransaction((tx) async {
      for (final (id, nome) in [('c1', 'Alimentari'), ('c2', 'Casa')]) {
        await tx.execute(
          'INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, NULL, 1, ?, ?)',
          [id, 'spesa', nome],
        );
      }
    });
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Corrente',
      tipo: 'corrente',
      saldoInizialeCent: 500000,
      dataSaldoIniziale: DateTime(2027, 1, 1),
    );
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Deposito',
      tipo: 'risparmio',
      dataSaldoIniziale: DateTime(2027, 1, 1),
    );
    Future<void> spesa(DateTime d, int cent, String categoria) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: d,
      descrizione: 'Spesa',
      categoryId: categoria,
    );
    await spesa(DateTime(2027, 1, 15), 80000, 'c2');
    await archivio.creaMovimento(
      accountId: conto,
      entrata: true,
      importoCent: 200000,
      data: DateTime(2027, 2, 1),
      descrizione: 'Stipendio',
    );
    await spesa(DateTime(2027, 2, 3), 60000, 'c2');
    await spesa(DateTime(2027, 2, 10), 30000, 'c1');
    await spesa(DateTime(2027, 2, 20), 10000, 'c1');
    await spesa(DateTime(2027, 3, 1), 99900, 'c1'); // marzo: non conta
    await archivio.creaTrasferimento(
      daContoId: conto,
      aContoId: deposito,
      importoCent: 50000,
      data: DateTime(2027, 2, 5),
    );
    await archivio.creaTrasferimento(
      daContoId: deposito,
      aContoId: conto,
      importoCent: 10000,
      data: DateTime(2027, 2, 25),
    );
    // il deposito vale di piu' (rivalutazione scritta dall'app): non sono soldi messi da parte
    await archivio.aggiornaValore(
      deposito,
      valoreCent: 40000 + 60000,
      data: DateTime(2027, 2, 26),
      descrizione: descrizioneAggiornamentoPrezzi,
    );
    await ArchivioInteressiDeposito(
      archivio,
      oggi: () => DateTime(2027, 3, 1),
    ).salva(deposito, const ImpostazioniInteressi(piano: PianoRevolut.metal));
    final interessiFebbraio =
        (await db.get('SELECT importo_cent FROM transactions WHERE id = ?', [
              ArchivioInteressiDeposito.idMese(deposito, 2027, 2),
            ]))['importo_cent']
            as int;
    expect(interessiFebbraio, greaterThan(0));

    final avvisi = ArchivioAvvisi(archivio, oggi: () => DateTime(2027, 3, 1, 10));
    final dati = await avvisi.datiMese(DateTime(2027, 2));
    expect(dati.entrateCent, 200000 + interessiFebbraio);
    expect(dati.usciteCent, 100000);
    expect(dati.usciteMesePrimaCent, 80000);
    expect(dati.messiDaParteCent, 40000);
    expect(dati.interessiCent, interessiFebbraio);
    expect(dati.categorie, [('Casa', 60000), ('Alimentari', 40000)]);

    final a = (await avvisi.riepilogoMese())!;
    expect(a.chiave, 'mese:2027-02');
    expect(a.titolo, 'Il tuo febbraio: ti sono rimasti ${formattaEuro(100000 + interessiFebbraio)}');
    expect(a.testo, contains('(+25% su gennaio)'));
    expect(a.testo, contains('Messi da parte ${formattaEuro(40000)}.'));
    expect(a.testo, contains('Interessi del deposito ${formattaEuro(interessiFebbraio)}.'));
    // prima delle 9 del primo e dopo il quinto giorno non arriva
    expect(await ArchivioAvvisi(archivio, oggi: () => DateTime(2027, 3, 1, 8)).riepilogoMese(), isNull);
    expect(await ArchivioAvvisi(archivio, oggi: () => DateTime(2027, 3, 6, 10)).riepilogoMese(), isNull);

    // si puo' spegnere
    expect((await avvisi.soglie()).riepilogoMese, isTrue);
    await avvisi.impostaSoglie(const SoglieAvvisi(riepilogoMese: false));
    expect((await avvisi.soglie()).riepilogoMese, isFalse);
  });

  test('conto deposito Revolut: trasferimenti dal conto principale, testo imparato, interessi come la banca', () async {
    final personale = await spazioPersonale();
    final revolut = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 500000,
      dataSaldoIniziale: DateTime(2026, 12, 1),
    );
    final deposito = await archivio.creaConto(
      spaceId: personale,
      nome: 'Conto deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 1000000,
      dataSaldoIniziale: DateTime(2026, 12, 1),
      contoPadreId: revolut,
    );
    expect((await archivio.datiConto(deposito)).contoPadreId, revolut);
    Map<String, dynamic> tx(String ref, String importo, String data, String info, {bool entrata = false}) => {
      'entry_reference': ref,
      'transaction_amount': {'currency': 'EUR', 'amount': importo},
      'credit_debit_indicator': entrata ? 'CRDT' : 'DBIT',
      'status': 'BOOK',
      'booking_date': data,
      'remittance_information': [info],
    };
    Future<int> saldo(String id) async =>
        (await archivio.conti().first).firstWhere((c) => c.id == id).saldoCent;

    await archivio.importaDaBanca(
      esito: leggiMovimentiBanca([
        tx('a', '300.00', '2026-12-05', 'Al conto deposito'),
        tx('b', '12.00', '2026-12-05', 'Bar Sport'),
        tx('c', '200.00', '2026-12-06', 'Trasferimento verso EUR Flessibile'),
      ]),
      accountId: revolut,
      nomeBanca: 'Revolut',
    );
    expect(await saldo(deposito), 1000000 + 30000);
    expect(await saldo(revolut), 500000 - 30000 - 1200 - 20000);
    expect((await archivio.totaliMese(DateTime(2026, 12)).first).usciteCent, 1200 + 20000);

    // un testo che l'app non conosce: lo si segna una volta dalla scheda del movimento
    VoceMovimento voce(String descrizione) =>
        movimentiCorrenti.firstWhere((m) => m.descrizione == descrizione && m.accountId == revolut);
    movimentiCorrenti = await archivio.movimenti().first;
    final sottoconto = (await archivio.sottoconti.elenco(contoPadreId: revolut)).single;
    expect(sottoconto.nome, 'Conto deposito');
    expect(
      await archivio.sottoconti.segnaTrasferimento(voce('Trasferimento verso EUR Flessibile'), sottoconto),
      0,
    );
    expect(await saldo(deposito), 1000000 + 30000 + 20000);
    expect((await archivio.totaliMese(DateTime(2026, 12)).first).usciteCent, 1200);
    movimentiCorrenti = await archivio.movimenti().first;
    expect(
      await archivio.sottoconti.nomeAltraGamba(voce('Trasferimento verso EUR Flessibile')),
      'Conto deposito',
    );

    // i prossimi con lo stesso testo vanno da soli
    await archivio.importaDaBanca(
      esito: leggiMovimentiBanca([
        tx('d', '100.00', '2026-12-08', 'Trasferimento verso EUR Flessibile'),
        tx('e', '50.00', '2026-12-09', 'Dal conto deposito', entrata: true),
      ]),
      accountId: revolut,
      nomeBanca: 'Revolut',
    );
    expect(await saldo(deposito), 1000000 + 30000 + 20000 + 10000 - 5000);

    // "non e' un trasferimento": sparisce la gamba nel deposito e la regola
    movimentiCorrenti = await archivio.movimenti().first;
    final ultimo = movimentiCorrenti.firstWhere(
      (m) =>
          m.descrizione == 'Trasferimento verso EUR Flessibile' &&
          m.data == DateTime(2026, 12, 8) &&
          m.accountId == revolut,
    );
    await archivio.segnaTrasferimento(ultimo, trasferimento: false);
    expect(await saldo(deposito), 1000000 + 30000 + 20000 - 5000);
    expect(await archivio.sottoconti.regole(), isEmpty);

    // interessi come Revolut, piano Metal: ogni giorno sul saldo di fine giornata
    final interessi = ArchivioInteressiDeposito(archivio, oggi: () => DateTime(2026, 12, 10));
    expect(await interessi.aggiorna(), 0, reason: 'senza impostazioni niente interessi');
    await db.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
      'interessi_deposito:$deposito',
      const ImpostazioniInteressi(piano: PianoRevolut.metal).comeTesto(),
    ]);
    expect(await interessi.aggiorna(), 1);
    final riga = await db.get(
      'SELECT t.id, t.tipo, t.data, t.importo_cent, t.descrizione, t.note, s.category_id FROM transactions t '
      'JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL '
      'WHERE t.account_id = ? AND t.deleted_at IS NULL AND t.tipo = ?',
      [deposito, 'entrata'],
    );
    expect(riga['id'], ArchivioInteressiDeposito.idMese(deposito, 2026, 12));
    expect(riga['descrizione'], 'Interessi di dicembre 2026');
    expect(riga['data'], '2026-12-10'); // accredito di ieri, arrivato oggi
    expect(riga['category_id'], idCategoria('entrata.patrimonio.rendimenti.interessi_sul_conto'));
    expect(riga['note'], startsWith(ArchivioInteressiDeposito.firma));
    // 9 giorni su circa 10.400 € al 2,50% lordo: circa 6,4 € lordi, 4,7 € netti
    expect(riga['importo_cent'] as int, inInclusiveRange(460, 480));
    expect(await interessi.aggiorna(), 0, reason: 'niente da cambiare');
    // il giorno dopo l'entrata del mese cresce
    final domani = ArchivioInteressiDeposito(archivio, oggi: () => DateTime(2026, 12, 11));
    expect(await domani.aggiorna(), 1);
    expect(
      (await db.get('SELECT importo_cent FROM transactions WHERE id = ?', [riga['id']]))['importo_cent']
          as int,
      greaterThan(riga['importo_cent'] as int),
    );
    // "Aggiorna saldo" con gli interessi gia' calcolati: una correzione, non altri interessi
    await archivio.aggiornaValore(
      deposito,
      valoreCent: await saldo(deposito) + 3,
      data: DateTime(2026, 12, 11),
      descrizione: 'Allineamento al saldo della banca',
    );
    expect(
      (await db.getAll("SELECT 1 FROM transactions WHERE account_id = ? AND tipo = 'entrata'", [
        deposito,
      ])).length,
      1,
    );
    // senza interessi automatici la differenza in piu' e' un'entrata "Interessi"
    await domani.salva(deposito, null);
    expect(
      await db.getAll(
        "SELECT 1 FROM transactions WHERE account_id = ? AND tipo = 'entrata' AND deleted_at IS NULL",
        [deposito],
      ),
      isEmpty,
    );
    await archivio.aggiornaValore(
      deposito,
      valoreCent: await saldo(deposito) + 470,
      data: DateTime(2026, 12, 11),
      interessi: true,
    );
    final manuali = await db.get(
      "SELECT descrizione, importo_cent FROM transactions WHERE account_id = ? AND tipo = 'entrata' "
      'AND deleted_at IS NULL',
      [deposito],
    );
    expect((manuali['descrizione'], manuali['importo_cent']), ('Interessi', 470));
  });

  test('tredicesima: proposta dallo stipendio di dicembre e riconosciuta nello stesso bonifico', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    final scadenze = ArchivioScadenze(db, utenteId: () => utente, oggi: () => DateTime(2026, 12, 9));
    final stipendi = [
      for (var m = 0; m < 12; m++)
        await archivio.creaMovimento(
          accountId: conto,
          entrata: true,
          // dicembre 2025: stipendio piu' tredicesima nello stesso bonifico
          importoCent: m == 0 ? 350000 : 180000,
          data: DateTime(2025, 12 + m, m == 0 ? 18 : 27),
          descrizione: 'AZIENDA ESEMPIO SPA STIPENDIO',
        ),
    ];
    final (idStipendio, _) = await scadenze.salva(
      spaceId: personale,
      tipo: 'stipendio',
      nome: 'Stipendio',
      importoCent: 180000,
      importoStimato: false,
      frequenza: const Frequenza(UnitaFrequenza.mese, giorno: 27),
      inizio: DateTime(2025, 12, 27),
      accountId: conto,
      testo: 'azienda esempio spa stipendio',
      movimentiDaCollegare: stipendi,
    );
    final proposte = await scadenze.proposteMensilita();
    expect(proposte, hasLength(1));
    final t = proposte.single;
    expect(t.stipendioId, idStipendio);
    expect(t.mensilita.tipo, MensilitaExtra.tredicesima);
    expect(t.mensilita.insiemeAlloStipendio, isTrue);
    expect(t.mensilita.importoCent, 170000);
    expect(t.proposta.prossima, DateTime(2026, 12, 18));
    expect(t.proposta.testo, isNot(contains('stipendio')));

    await scadenze.salva(
      spaceId: personale,
      tipo: 'stipendio',
      nome: t.proposta.nome,
      importoCent: t.proposta.importoCent,
      importoStimato: true,
      frequenza: const Frequenza(UnitaFrequenza.anno),
      inizio: DateTime(2025, 12, 18),
      accountId: conto,
      testo: t.proposta.testo,
    );
    expect(await scadenze.proposteMensilita(), isEmpty);
    final elenco = await scadenze.elenco();
    final tredicesima = elenco.firstWhere((s) => s.nome == 'Tredicesima');
    // pagata dentro il bonifico di dicembre 2025: non e' in ritardo
    expect(tredicesima.pagamenti, [DateTime(2025, 12, 18)]);
    expect(tredicesima.importiPagati, [(DateTime(2025, 12, 18), 170000)]);
    expect(tredicesima.stato.prossima, DateTime(2026, 12, 18));
    final stipendio = elenco.firstWhere((s) => s.id == idStipendio);
    expect(stipendio.importiPagati.first, (DateTime(2025, 12, 18), 180000));

    // "Non ce l'ho": la quattordicesima non e' proposta, la tredicesima scartata non torna
    await scadenze.scartaMensilita(idStipendio, MensilitaExtra.tredicesima);
  });

  test('50/30/20, autonomia, spese insolite, data degli obiettivi e patrimonio tra 12 mesi', () async {
    final personale = await spazioPersonale();
    final adesso = DateTime.now();
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    for (final (chiave, parent, livello, necessita) in [
      ('spesa.casa', null, 1, null),
      ('spesa.casa.alimentari', 'spesa.casa', 2, 'essenziale'),
      ('spesa.trasporti', null, 1, null),
      ('spesa.trasporti.carburante', 'spesa.trasporti', 2, 'importante'),
      ('spesa.svago', null, 1, null),
      ('spesa.svago.ristoranti', 'spesa.svago', 2, 'discrezionale'),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, necessita) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          'spesa',
          chiave,
          chiave,
          necessita,
        ],
      );
    }
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 300000,
      dataSaldoIniziale: DateTime(oggi.year, oggi.month - 7, 1),
    );
    Future<void> uscita(DateTime d, int cent, String chiave, String descrizione) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: d,
      descrizione: descrizione,
      categoryId: idCategoria(chiave),
    );
    for (var i = 1; i <= 6; i++) {
      final m = DateTime(oggi.year, oggi.month - i);
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(m.year, m.month, 27),
        descrizione: 'Stipendio',
      );
      await uscita(DateTime(m.year, m.month, 3), 30000, 'spesa.casa.alimentari', 'ESSELUNGA 1234');
      await uscita(DateTime(m.year, m.month, 17), 30000, 'spesa.casa.alimentari', 'ESSELUNGA 99');
      await uscita(DateTime(m.year, m.month, 10), 30000, 'spesa.trasporti.carburante', 'Distributore');
      await uscita(DateTime(m.year, m.month, 20), 60000, 'spesa.svago.ristoranti', 'Pizzeria Esempio');
    }
    // una spesa enorme nello stesso supermercato, oggi
    await uscita(oggi, 80000, 'spesa.casa.alimentari', 'ESSELUNGA 5');

    final s = await archivio.consigli.salute();
    final r = s.regola!;
    expect(r.entrateCent, 200000);
    expect(r.necessitaCent, 90000);
    expect(r.desideriCent, 60000);
    expect(r.risparmioCent, 50000);
    expect(r.rispettata, isTrue);
    final a = s.autonomia!;
    // 300.000 + 6 * 50.000 - 80.000 sul conto, 1.500 € di spese al mese, 900 € necessarie
    expect(a.liquidiCent, 520000);
    expect(a.mesi, closeTo(520000 / 150000, 0.001));
    expect(a.mesiSoloNecessita, closeTo(520000 / 90000, 0.001));

    final consigli = await archivio.consigli.calcola();
    final insolita = consigli.where((c) => c.tipo == 'spesa_anomala').toList();
    expect(insolita, hasLength(1));
    expect(insolita.single.titolo, contains(formattaEuro(80000)));

    final piani = ArchivioPiani(archivio);
    final id = await piani.salvaObiettivo(spaceId: personale, nome: 'Auto', importoCent: 300000);
    await db.execute('UPDATE goals SET created_at = ? WHERE id = ?', [
      DateTime(oggi.year, oggi.month, oggi.day - 120).toUtc().toIso8601String(),
      id,
    ]);
    for (final giorni in [80, 50, 20]) {
      await piani.versa(
        goalId: id,
        spaceId: personale,
        importoCent: 30000,
        data: DateTime(oggi.year, oggi.month, oggi.day - giorni),
      );
    }
    final o = (await piani.elencoObiettivi()).single.andamento;
    expect(o.ritmoMensileCent, (90000 * 30.44 / 90).round());
    expect(o.dataPrevista, DateTime(oggi.year, oggi.month + 7)); // 2.100 € a 304 € al mese
    expect(o.mesiOltreScadenza, isNull);

    final andamento = await archivio.patrimonio.calcola(
      dal: DateTime(oggi.year, oggi.month, oggi.day - 180),
      al: oggi,
    );
    final p = proiettaPatrimonio(giorni: andamento.giorni, totale: andamento.totale, oggi: oggi)!;
    expect(p.oggiCent, 520000);
    expect(p.alMeseCent, greaterThan(20000)); // circa 500 € al mese messi da parte
    expect(p.alMeseCent, lessThan(80000));
  });

  test('soldi con gli amici: chi deve quanto, restituzioni, promemoria come avviso', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    final cena = await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 8000,
      data: DateTime(2026, 12, 5),
      descrizione: 'Ristorante',
    );
    final amici = archivio.amici;
    await amici.aggiungi(
      spaceId: personale,
      persona: ' Luca ',
      importoCent: 4000,
      data: DateTime(2026, 12, 5),
      descrizione: 'Cena',
      transactionId: cena,
      promemoria: DateTime(2026, 12, 12),
    );
    await amici.aggiungi(
      spaceId: personale,
      persona: 'Sara',
      importoCent: -2500,
      data: DateTime(2026, 12, 6),
    );
    expect(
      () => amici.aggiungi(spaceId: personale, persona: 'X', importoCent: 0, data: DateTime(2026)),
      throwsArgumentError,
    );

    var elenco = await amici.elenco();
    expect(elenco.map((p) => p.persona), ['Sara', 'Luca']);
    expect(await amici.persone(), ['Sara', 'Luca']);
    final luca = elenco.last;
    expect(luca.transactionId, cena);
    expect(luca.promemoria, DateTime(2026, 12, 12));

    await amici.restituito(luca, cent: 1500);
    elenco = await amici.elenco();
    expect(elenco.last.restanteCent, 2500);
    expect(elenco.last.aperto, isTrue);
    var s = situazioneAmici(elenco);
    expect(s.tiDevonoCent, 2500);
    expect(s.deviCent, 2500);

    // il giorno del promemoria arriva l'avviso
    final canale = CanaleFinto(programmabile: false);
    final gestore = GestoreAvvisi(
      archivio,
      canale,
      pronto: () => true,
      oggi: () => DateTime(2026, 12, 12, 10),
    );
    await gestore.controlla(); // la prima volta segna solo il punto di partenza
    final avvisi = await gestore.controlla();
    expect(avvisi.map((a) => a.titolo), contains('Luca ti deve ancora ${formattaEuro(2500)}'));
    expect(await gestore.controlla(), isEmpty); // una volta sola

    await amici.restituito(elenco.last, il: DateTime(2026, 12, 13));
    elenco = await amici.elenco();
    expect(elenco.last.aperto, isFalse);
    expect(elenco.last.saldatoIl, DateTime(2026, 12, 13));
    s = situazioneAmici(elenco);
    expect(s.persone.map((p) => p.persona), ['Sara']);

    await amici.impostaPromemoria(elenco.first.id, DateTime(2027, 1, 10));
    expect((await amici.elenco()).first.promemoria, DateTime(2027, 1, 10));
    await amici.elimina(elenco.first.id);
    expect((await amici.elenco()).map((p) => p.persona), ['Luca']);
  });

  test('viaggi: etichetta, spese di piu\' spazi, valuta, riepilogo e avvisi del budget', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final comune = await archivio.creaConto(spaceId: coppia, nome: 'Cointestato', tipo: 'corrente');
    final mio = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    final viaggi = ArchivioViaggi(archivio, oggi: () => DateTime(2027, 3, 12));
    final id = await viaggi.crea(
      spaceId: coppia,
      nome: 'Londra',
      dal: DateTime(2027, 3, 10),
      al: DateTime(2027, 3, 14),
      budgetCent: 100000,
      valuta: 'GBP',
      cambio: 0.85,
    );
    expect(
      () => viaggi.crea(spaceId: coppia, nome: 'X', dal: DateTime(2027, 3, 10), al: DateTime(2027, 3, 1)),
      throwsArgumentError,
    );
    var v = (await viaggi.elenco()).single;
    expect(v.id, id);
    expect(v.cambio, 0.85);
    expect((await archivio.etichette.elenco(spaceId: coppia).first).map((e) => e.nome), ['Londra']);

    final volo = await archivio.creaMovimento(
      accountId: comune,
      entrata: false,
      importoCent: 30000,
      data: DateTime(2027, 3, 10),
      descrizione: 'Volo',
    );
    final pub = await archivio.creaMovimento(
      accountId: mio,
      entrata: false,
      importoCent: 4000,
      data: DateTime(2027, 3, 11),
      descrizione: 'Pub',
    );
    await archivio.creaMovimento(
      accountId: mio,
      entrata: false,
      importoCent: 999,
      data: DateTime(2027, 4, 1),
      descrizione: 'Fuori periodo',
    );
    expect([for (final m in await viaggi.daAggiungere(v).first) m.descrizione], ['Volo', 'Pub']);
    await viaggi.aggiungiMovimento(v, transactionId: volo, spaceId: coppia);
    await viaggi.aggiungiMovimento(v, transactionId: pub, spaceId: personale);
    expect(await viaggi.daAggiungere(v).first, isEmpty);

    // 42,50 sterline in contanti = 50 euro
    final taxi = await viaggi.nuovaSpesa(
      v,
      accountId: mio,
      importoCent: 4250,
      inValuta: true,
      data: DateTime(2027, 3, 12),
      descrizione: 'Taxi',
    );
    final riga = await db.get('SELECT importo_cent, note FROM transactions WHERE id = ?', [taxi]);
    expect(riga['importo_cent'], -5000);
    expect(riga['note'], 'Pagato 42,50 GBP (1 € = 0,85 GBP)');

    var r = await viaggi.riepilogo(v);
    expect(r.totaleCent, 39000);
    expect(r.spese.map((s) => s.descrizione), ['Taxi', 'Pub', 'Volo']);
    expect(r.restanteCent, 61000);
    expect(avvisiViaggi([r]), isEmpty);

    await viaggi.togliMovimento(v, pub);
    r = await viaggi.riepilogo(v);
    expect(r.totaleCent, 35000);

    // rinominando il viaggio cambia anche l'etichetta e le spese restano
    await viaggi.modifica(
      v,
      nome: 'Londra 2027',
      dal: v.dal,
      al: v.al,
      budgetCent: 40000,
      valuta: 'GBP',
      cambio: 0.85,
    );
    v = (await viaggi.elenco()).single;
    expect(v.nome, 'Londra 2027');
    r = await viaggi.riepilogo(v);
    expect(r.totaleCent, 35000);
    expect(avvisiViaggi([r]).single.chiave, 'viaggio:$id:80');

    final avvisi = ArchivioAvvisi(archivio, oggi: () => DateTime(2027, 3, 12, 9));
    expect((await avvisi.viaggiDaControllare()).single.viaggio.id, id);

    await viaggi.elimina(id);
    expect(await viaggi.elenco(), isEmpty);
  });

  test('flusso dei soldi e calendario delle spese', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    final risparmi = await archivio.creaConto(spaceId: personale, nome: 'Risparmi', tipo: 'risparmio');
    for (final (chiave, parent, livello, tipo, conta) in [
      ('spesa.casa', null, 1, 'spesa', 1),
      ('spesa.casa.abitazione', 'spesa.casa', 2, 'spesa', 1),
      ('spesa.casa.abitazione.affitto', 'spesa.casa.abitazione', 3, 'spesa', 1),
      ('spesa.alimentari', null, 1, 'spesa', 1),
      ('spesa.alimentari.spesa', 'spesa.alimentari', 2, 'spesa', 1),
      ('spesa.risparmio', null, 1, 'spesa', 0),
      ('spesa.risparmio.accantonamenti', 'spesa.risparmio', 2, 'spesa', 0),
      ('entrata.lavoro', null, 1, 'entrata', 1),
      ('entrata.lavoro.stipendio', 'entrata.lavoro', 2, 'entrata', 1),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, conta_come_spesa) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          idCategoria(chiave),
          parent == null ? null : idCategoria(parent),
          livello,
          tipo,
          chiave.split('.').last,
          chiave,
          conta,
        ],
      );
    }
    Future<String> mov(int cent, int giorno, String desc, String? cat, {bool entrata = false}) =>
        archivio.creaMovimento(
          accountId: conto,
          entrata: entrata,
          importoCent: cent,
          data: DateTime(2026, 11, giorno),
          descrizione: desc,
          categoryId: cat == null ? null : idCategoria(cat),
        );
    await mov(200000, 27, 'Stipendio', 'entrata.lavoro.stipendio', entrata: true);
    final affitto = await mov(70000, 2, 'Affitto', 'spesa.casa.abitazione.affitto');
    await db.execute("UPDATE transactions SET recurrence_id = 'r1' WHERE id = ?", [affitto]);
    await mov(4000, 2, 'Supermercato', 'spesa.alimentari.spesa');
    await mov(6000, 10, 'Supermercato', 'spesa.alimentari.spesa');
    await mov(30000, 20, 'Versamento risparmi', 'spesa.risparmio.accantonamenti');
    await archivio.creaTrasferimento(
      daContoId: conto,
      aContoId: risparmi,
      importoCent: 10000,
      data: DateTime(2026, 11, 21),
    );
    await mov(1000, 5, 'Fuori periodo', 'spesa.alimentari.spesa');
    await db.execute("UPDATE transactions SET data = '2026-10-31' WHERE descrizione = 'Fuori periodo'");

    final f = await archivio.flusso(da: DateTime(2026, 11), a: DateTime(2026, 12)).first;
    expect([for (final n in f.ingressi) (n.nome, n.cent)], [('stipendio', 200000)]);
    expect(
      [for (final n in f.uscite) (n.nome, n.cent, n.tipo)],
      [
        ('casa', 70000, TipoNodo.spesa),
        ('alimentari', 10000, TipoNodo.spesa),
        ('Messo da parte', 30000, TipoNodo.accantonato),
        ('Rimasto', 90000, TipoNodo.rimasto),
      ],
    );

    var c = await archivio.calendario(DateTime(2026, 11)).first;
    expect(c.giorni, hasLength(30));
    expect(c.giorni[1].spesoCent, 74000);
    expect(c.giorni[1].movimenti, 2);
    expect(c.giorni[9].spesoCent, 6000);
    expect(c.giorni[19].spesoCent, 0); // i versamenti nei risparmi non sono spese
    expect(c.totaleCent, 80000);
    c = await archivio.calendario(DateTime(2026, 11), senzaFisse: true).first;
    expect(c.giorni[1].spesoCent, 4000);

    final giorno = await archivio.speseDelGiorno(DateTime(2026, 11, 2));
    expect(
      [for (final x in giorno) (x.descrizione, x.importoCent, x.fissa)],
      [('Affitto', 70000, true), ('Supermercato', 4000, false)],
    );
  });

  test('garanzie: proposte dagli acquisti durevoli, scadenza e avviso', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    for (final (chiave, parent, livello) in [
      ('spesa.casa', null, 1),
      ('spesa.casa.arredamento', 'spesa.casa', 2),
      ('spesa.casa.arredamento.elettrodomestici', 'spesa.casa.arredamento', 3),
      ('spesa.alimentari', null, 1),
      ('spesa.alimentari.spesa', 'spesa.alimentari', 2),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave],
      );
    }
    final lavatrice = await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 39900,
      data: DateTime(2024, 12, 20),
      descrizione: 'Negozio Esempio',
      categoryId: idCategoria('spesa.casa.arredamento.elettrodomestici'),
    );
    final frullatore = await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 4900,
      data: DateTime(2026, 11, 2),
      descrizione: 'Casalinghi',
      categoryId: idCategoria('spesa.casa.arredamento.elettrodomestici'),
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 9000,
      data: DateTime(2026, 11, 3),
      descrizione: 'Supermercato',
      categoryId: idCategoria('spesa.alimentari.spesa'),
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 50000,
      data: DateTime(2024, 1, 3),
      descrizione: 'Troppo vecchio',
      categoryId: idCategoria('spesa.casa.arredamento.elettrodomestici'),
    );

    final garanzie = ArchivioGaranzie(archivio, oggi: () => DateTime(2026, 12, 8));
    Future<List<String>> proposte() async => [
      for (final a in await garanzie.proposte().first) a.transactionId,
    ];
    expect(await proposte(), [frullatore, lavatrice]);

    await garanzie.aggiungi(
      spaceId: personale,
      prodotto: 'Lavatrice',
      negozio: 'Negozio Esempio',
      dataAcquisto: DateTime(2024, 12, 20),
      scadenza: scadenzaGaranzia(DateTime(2024, 12, 20)),
      transactionId: lavatrice,
    );
    await garanzie.scarta(frullatore);
    expect(await proposte(), isEmpty);
    expect(
      () => garanzie.aggiungi(
        spaceId: personale,
        prodotto: 'X',
        dataAcquisto: DateTime(2026, 2, 1),
        scadenza: DateTime(2026, 1, 1),
      ),
      throwsArgumentError,
    );

    final elenco = await garanzie.elenco();
    expect(elenco.single.scadenza, DateTime(2026, 12, 20));
    expect((await garanzie.diMovimento(lavatrice).first)?.prodotto, 'Lavatrice');
    expect((await garanzie.garanzie().first).single.stato(DateTime(2026, 12, 8)), StatoGaranzia.inScadenza);

    final canale = CanaleFinto(programmabile: false);
    final gestore = GestoreAvvisi(
      archivio,
      canale,
      pronto: () => true,
      oggi: () => DateTime(2026, 12, 8, 10),
    );
    await gestore.controlla();
    final avvisi = await gestore.controlla();
    expect(avvisi.map((a) => a.titolo), contains('La garanzia di Lavatrice scade il 20/12/2026'));
    expect(await gestore.controlla(), isEmpty);

    await garanzie.modifica(
      elenco.single.id,
      prodotto: 'Lavatrice 8 kg',
      dataAcquisto: DateTime(2024, 12, 20),
      scadenza: DateTime(2027, 12, 20),
      negozio: 'Negozio Esempio',
    );
    expect((await garanzie.elenco()).single.prodotto, 'Lavatrice 8 kg');
    await garanzie.elimina(elenco.single.id);
    expect(await garanzie.elenco(), isEmpty);
  });

  test(
    'piano di risparmio: entrate vere e attese, spese necessarie senza le annuali, gia\' messo da parte',
    () async {
      final spazio = await spazioPersonale();
      final conto = await archivio.creaConto(
        spaceId: spazio,
        nome: 'Revolut',
        tipo: 'corrente',
        dataSaldoIniziale: DateTime(2026, 6, 1),
      );
      final salvadanaio = await archivio.creaConto(
        spaceId: spazio,
        nome: 'Salvadanaio',
        tipo: 'salvadanaio',
        dataSaldoIniziale: DateTime(2026, 6, 1),
      );
      for (final (chiave, parent, livello, necessita) in [
        ('spesa.casa', null, 1, null),
        ('spesa.casa.abitazione', 'spesa.casa', 2, 'essenziale'),
        ('spesa.svago', null, 1, null),
        ('spesa.svago.uscite', 'spesa.svago', 2, 'discrezionale'),
        ('spesa.auto', null, 1, null),
        ('spesa.auto.assicurazione', 'spesa.auto', 2, 'importante'),
      ]) {
        await db.execute(
          'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave, necessita) VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            idCategoria(chiave),
            parent == null ? null : idCategoria(parent),
            livello,
            'spesa',
            chiave,
            chiave,
            necessita,
          ],
        );
      }
      Future<String> movimento(DateTime data, int cent, {String? categoria}) => archivio.creaMovimento(
        accountId: conto,
        entrata: cent > 0,
        importoCent: cent.abs(),
        data: data,
        descrizione: 'prova',
        categoryId: categoria == null ? null : idCategoria(categoria),
      );
      String? assicurazione;
      for (var m = 6; m <= 12; m++) {
        await movimento(DateTime(2026, m, 1), 200000);
        await movimento(DateTime(2026, m, 3), -70000, categoria: 'spesa.casa.abitazione');
        if (m < 12) {
          await movimento(DateTime(2026, m, 10), -30000, categoria: 'spesa.svago.uscite');
          await movimento(DateTime(2026, m, 15), -5000); // senza categoria: conta come necessaria
        }
        if (m == 9) {
          assicurazione = await movimento(
            DateTime(2026, 9, 20),
            -60000,
            categoria: 'spesa.auto.assicurazione',
          );
        }
      }
      // dicembre: tredicesima, una spesa per svago, 500 € nel salvadanaio
      await movimento(DateTime(2026, 12, 5), 150000);
      await movimento(DateTime(2026, 12, 6), -12000, categoria: 'spesa.svago.uscite');
      await archivio.creaTrasferimento(
        daContoId: conto,
        aContoId: salvadanaio,
        importoCent: 50000,
        data: DateTime(2026, 12, 2),
      );
      final scadenze = ArchivioScadenze(db, utenteId: () => utente, oggi: () => DateTime(2026, 12, 10));
      await scadenze.salva(
        spaceId: spazio,
        tipo: 'assicurazione',
        nome: 'Assicurazione auto',
        importoCent: -60000,
        importoStimato: false,
        frequenza: const Frequenza(UnitaFrequenza.anno, giorno: 20, mese: 9),
        inizio: DateTime(2026, 9, 20),
        accountId: conto,
        movimentiDaCollegare: [assicurazione!],
      );
      // un premio atteso a fine mese
      await scadenze.salva(
        spaceId: spazio,
        tipo: 'altro',
        nome: 'Premio',
        importoCent: 100000,
        importoStimato: false,
        frequenza: const Frequenza(UnitaFrequenza.mese),
        inizio: DateTime(2026, 12, 20),
        fine: DateTime(2026, 12, 20),
        accountId: conto,
      );
      final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 10));
      final vacanza = await piani.salvaObiettivo(
        spaceId: spazio,
        nome: 'Vacanza',
        importoCent: 120000,
        scadenza: DateTime(2027, 6, 30),
      );
      await piani.versa(goalId: vacanza, spaceId: spazio, importoCent: 10000, data: DateTime(2026, 12, 8));

      final archivioPiano = ArchivioPianoRisparmio(archivio, oggi: () => DateTime(2026, 12, 10));
      final (d, sufficienti) = await archivioPiano.leggiDati();
      expect(sufficienti, isTrue);
      expect(d.entrateAbitualiCent, 200000);
      expect(d.entrateMeseCent, 200000 + 150000 + 100000); // arrivate + premio atteso
      expect(d.necessitaCent, 75000); // affitto e spese senza categoria, non l'assicurazione
      final acc = ArchivioAccantonamenti(
        archivio,
        oggi: () => DateTime(2026, 12, 10),
      ).calcola(await scadenze.elenco());
      expect(acc.mensileCent, greaterThan(0));
      expect(d.accantonamentiCent, acc.mensileCent);
      // Revolut: 6 mesi da 950 €, meno l'assicurazione, piu' dicembre; salvadanaio 500 €
      expect(d.liquidiCent, 6 * 95000 - 60000 + (350000 - 70000 - 12000 - 50000) + 50000);
      expect(d.messoDaParteCent, 50000 + 10000);
      expect(d.desideriSpesiCent, 12000);
      expect(d.obiettivi.single.nome, 'Vacanza');
      expect(d.obiettivi.single.alMeseCent, (110000 / 7).ceil());
      expect(d.fondoComeObiettivo, isFalse);

      final tutti = await archivioPiano.calcola();
      expect(tutti.scelta, IntensitaRisparmio.forte);
      expect(tutti.piano.extraCent, 250000);
      expect(
        tutti.perIntensita[IntensitaRisparmio.forte]!.obiettivoCent,
        greaterThan(tutti.perIntensita[IntensitaRisparmio.equilibrato]!.obiettivoCent),
      );
      await archivioPiano.scegliIntensita(IntensitaRisparmio.equilibrato);
      expect((await archivioPiano.calcola()).scelta, IntensitaRisparmio.equilibrato);

      // stipendio arrivato il primo del mese: a 9 giorni il piano e' ancora indietro
      final conStipendio = await archivioPiano.calcola();
      expect(conStipendio.stipendioIl, DateTime(2026, 12, 1));
      expect((await archivioPiano.avvisi()).single.chiave, 'risparmi:2026-12:promemoria');
      expect(await archivioPiano.contiDallaBanca(), isEmpty);

      // un obiettivo per il fondo emergenza sostituisce la quota del fondo
      await piani.salvaObiettivo(spaceId: spazio, nome: 'Fondo emergenze', importoCent: 500000);
      expect((await archivioPiano.leggiDati()).$1.fondoComeObiettivo, isTrue);
    },
  );

  test(
    'piano di risparmio: primo mese a meta\' escluso, entrate scritte a mano, viaggi tra le spese previste',
    () async {
      final spazio = await spazioPersonale();
      final conto = await archivio.creaConto(
        spaceId: spazio,
        nome: 'Revolut',
        tipo: 'corrente',
        saldoInizialeCent: 300000,
        dataSaldoIniziale: DateTime(2026, 9, 15),
      );
      Future<String> movimento(DateTime data, int cent) => archivio.creaMovimento(
        accountId: conto,
        entrata: cent > 0,
        importoCent: cent.abs(),
        data: data,
        descrizione: 'prova',
      );
      // banca collegata dal 15 settembre: settembre ha solo una parte delle entrate
      await movimento(DateTime(2026, 9, 15), 50000);
      await movimento(DateTime(2026, 10, 27), 180000);
      await movimento(DateTime(2026, 11, 27), 260000);
      await movimento(DateTime(2026, 11, 28), -20000);
      final oggi = DateTime(2026, 12, 10);
      final archivioPiano = ArchivioPianoRisparmio(archivio, oggi: () => oggi);

      // con meno di 6 mesi la media dei mesi interi (settembre no)
      expect((await archivioPiano.leggiDati()).$1.entrateAbitualiCent, (180000 + 260000) ~/ 2);
      expect((await archivioPiano.calcola()).abitualiManuali, isFalse);

      // scritte a mano
      await archivioPiano.scriviEntrateAbituali(200000);
      expect(await archivioPiano.entrateAbitualiScritte(), 200000);
      expect((await archivioPiano.leggiDati()).$1.entrateAbitualiCent, 200000);
      expect((await archivioPiano.calcola()).abitualiManuali, isTrue);
      await archivioPiano.scriviEntrateAbituali(null);
      expect(await archivioPiano.entrateAbitualiScritte(), isNull);
      expect((await archivioPiano.leggiDati()).$1.entrateAbitualiCent, (180000 + 260000) ~/ 2);

      // un viaggio con budget: quanto resta conta come spesa prevista il giorno della partenza
      final viaggi = ArchivioViaggi(archivio, oggi: () => oggi);
      final firenze = await viaggi.crea(
        spaceId: spazio,
        nome: 'Firenze',
        dal: DateTime(2026, 12, 19),
        al: DateTime(2026, 12, 21),
        budgetCent: 60000,
      );
      await viaggi.crea(
        spaceId: spazio,
        nome: 'Senza budget',
        dal: DateTime(2027, 1, 5),
        al: DateTime(2027, 1, 6),
      );
      await viaggi.crea(
        spaceId: spazio,
        nome: 'Gia\' fatto',
        dal: DateTime(2026, 11, 1),
        al: DateTime(2026, 11, 3),
        budgetCent: 50000,
      );
      final albergo = await movimento(DateTime(2026, 12, 5), -15000);
      final v = (await viaggi.elenco()).firstWhere((v) => v.id == firenze);
      await viaggi.aggiungiMovimento(v, transactionId: albergo, spaceId: spazio);
      final previsto = (await viaggi.previsti()).single;
      expect(previsto.nome, 'Viaggio: Firenze');
      expect(previsto.restanteCent, 45000);
      expect(previsto.giorno, DateTime(2026, 12, 19));

      final scadenze = await ArchivioScadenze(db, utenteId: () => utente, oggi: () => oggi).elenco();
      final acc = ArchivioAccantonamenti(
        archivio,
        oggi: () => oggi,
      ).calcola(scadenze, viaggi: await viaggi.previsti());
      expect(acc.voci.single.spesa.nome, 'Viaggio: Firenze');
      expect(acc.mensileCent, 45000);
      expect((await archivioPiano.leggiDati()).$1.accantonamentiCent, 45000);

      final previsione = (await ArchivioPrevisione(
        archivio,
        orologio: () => DateTime(2026, 12, 10, 10),
      ).calcola()).first.previsione;
      final voce = previsione.voci.singleWhere((v) => v.nome == 'Viaggio: Firenze');
      expect(voce.importoCent, -45000);
      expect(voce.data, DateTime(2026, 12, 19));
    },
  );

  test(
    'due correzioni del saldo nello stesso giorno diventano una sola, e spariscono se si annullano',
    () async {
      final personale = await spazioPersonale();
      final deposito = await archivio.creaConto(
        spaceId: personale,
        nome: 'Deposito',
        tipo: 'risparmio',
        saldoInizialeCent: 1000000,
        dataSaldoIniziale: DateTime(2026, 11, 1),
      );
      const testo = ArchivioInteressiDeposito.descrizioneAllineamento;
      final giorno = DateTime(2026, 12, 9);
      Future<List<Map<String, Object?>>> correzioni() => db.getAll(
        'SELECT id, importo_cent, deleted_at FROM transactions WHERE account_id = ? AND descrizione = ?',
        [deposito, testo],
      );

      // la banca dice 13.500 € in piu': un bonifico non ancora registrato
      final prima = await archivio.aggiornaValore(
        deposito,
        valoreCent: 2350000,
        data: giorno,
        descrizione: testo,
      );
      expect((await correzioni()).single['importo_cent'], 1350000);
      // si registra il bonifico vero e si riallinea: la correzione si annulla invece di raddoppiare
      await archivio.creaMovimento(
        accountId: deposito,
        entrata: true,
        importoCent: 1350000,
        data: giorno,
        descrizione: 'Bonifico',
      );
      final seconda = await archivio.aggiornaValore(
        deposito,
        valoreCent: 2350000,
        data: giorno,
        descrizione: testo,
      );
      expect(seconda, prima);
      expect((await correzioni()).single['deleted_at'], isNotNull);
      expect((await archivio.conti().first).single.saldoCent, 2350000);

      // due ritocchi piccoli lo stesso giorno: una riga sola con la somma
      final terza = await archivio.aggiornaValore(
        deposito,
        valoreCent: 2350500,
        data: giorno,
        descrizione: testo,
      );
      expect(terza, isNot(prima));
      final quarta = await archivio.aggiornaValore(
        deposito,
        valoreCent: 2351000,
        data: giorno,
        descrizione: testo,
      );
      expect(quarta, terza);
      final vive = (await correzioni()).where((r) => r['deleted_at'] == null).toList();
      expect(vive.single['importo_cent'], 1000);
      // un altro giorno e' un'altra correzione
      final domani = await archivio.aggiornaValore(
        deposito,
        valoreCent: 2351500,
        data: DateTime(2026, 12, 10),
        descrizione: testo,
      );
      expect(domani, isNot(terza));
    },
  );

  test('una scadenza con categoria di entrata resta un\'entrata anche se salvata col meno', () async {
    final personale = await spazioPersonale();
    const chiave = 'entrata.lavoro.mensilita_bonus.tredicesima';
    await db.execute(
      'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, NULL, 1, ?, ?, ?)',
      [idCategoria(chiave), 'entrata', 'Tredicesima', chiave],
    );
    final conto = await archivio.creaConto(spaceId: personale, nome: 'Revolut', tipo: 'corrente');
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'altro',
      nome: 'Tredicesima',
      importoCent: -150000,
      importoStimato: false,
      frequenza: Frequenza.annuale,
      inizio: DateTime(2026, 12, 16),
      accountId: conto,
      categoryId: idCategoria(chiave),
      testo: 'tredicesima',
    );
    final t = (await archivio.scadenze.scadenze().first).single;
    expect(t.entrata, isTrue);
    expect(t.importoCent, 150000);
  });

  test(
    'mese cominciato a meta\' e mese normale: piano di risparmio, salute e Analisi raccontano lo stesso',
    () async {
      final personale = await spazioPersonale();
      final conto = await archivio.creaConto(
        spaceId: personale,
        nome: 'Revolut',
        tipo: 'corrente',
        saldoInizialeCent: 100000,
        dataSaldoIniziale: DateTime(2026, 9, 15),
      );
      Future<void> m(DateTime data, int cent, {bool entrata = false}) => archivio.creaMovimento(
        accountId: conto,
        entrata: entrata,
        importoCent: cent,
        data: data,
        descrizione: entrata ? 'Stipendio' : 'Spese',
      );
      // banca collegata il 15 settembre: di settembre c'e' solo mezzo mese
      await m(DateTime(2026, 9, 15), 20000);
      await m(DateTime(2026, 9, 27), 50000, entrata: true);
      await m(DateTime(2026, 10, 27), 200000, entrata: true);
      await m(DateTime(2026, 10, 5), 120000);
      await m(DateTime(2026, 11, 27), 240000, entrata: true);
      await m(DateTime(2026, 11, 5), 140000);
      await m(DateTime(2026, 12, 5), 30000);
      DateTime oggi() => DateTime(2026, 12, 10, 9);

      expect(await archivio.meseParziale(), '2026-09');
      // mese normale: media di ottobre e novembre, settembre (parziale) e dicembre (in corso) fuori
      final (piano, _) = await ArchivioPianoRisparmio(archivio, oggi: oggi).leggiDati();
      expect(piano.entrateAbitualiCent, 220000);
      final consigli = await ArchivioConsigli(archivio, oggi: oggi).leggiDati();
      expect(consigli.entrateAbitualiCent, 220000);
      expect(consigli.mesi.where((x) => !x.vuoto).map((x) => x.mese.month), [10, 11]);
      final salute = calcolaSalute(consigli);
      expect(salute.entrateMensiliCent, 220000);
      expect(salute.mesiAnalizzati, 2);
      final analisi = await archivio.analisi(da: DateTime(2026, 1), a: DateTime(2026, 12)).first;
      expect(analisi.meseParziale, '2026-09');

      // con le entrate scritte a mano vincono quelle, dappertutto
      await ArchivioPianoRisparmio(archivio).scriviEntrateAbituali(250000);
      expect((await ArchivioConsigli(archivio, oggi: oggi).leggiDati()).entrateAbitualiCent, 250000);
      expect(
        ArchivioPianoRisparmio.entrateNormali(
          {'2026-09': 50000, '2026-10': 200000, '2026-11': 240000, '2026-12': 999},
          meseCorrente: '2026-12',
          meseParziale: '2026-09',
        ),
        220000,
      );
      // senza altri mesi il parziale resta l'unico dato
      expect(
        ArchivioPianoRisparmio.entrateNormali(
          {'2026-09': 50000},
          meseCorrente: '2026-12',
          meseParziale: '2026-09',
        ),
        50000,
      );
      // con sei mesi la mediana: una tredicesima non la sposta
      final sei = {for (var mese = 5; mese <= 10; mese++) '2026-${mese.toString().padLeft(2, '0')}': 200000};
      sei['2026-11'] = 450000;
      expect(ArchivioPianoRisparmio.entrateNormali(sei, meseCorrente: '2026-12'), 200000);
    },
  );

  test('quanto posso spendere: saldo meno scadenze fino allo stipendio e piano del mese', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 150000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    await archivio.creaConto(
      spaceId: personale,
      nome: 'Deposito',
      tipo: 'risparmio',
      saldoInizialeCent: 500000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    for (final mese in [9, 10, 11]) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(2026, mese, 27),
        descrizione: 'Stipendio',
      );
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 200000,
        data: DateTime(2026, mese, 28),
        descrizione: 'Spese del mese',
      );
    }
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -60000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: conto,
    );
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'stipendio',
      nome: 'Stipendio',
      importoCent: 200000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 27),
      accountId: conto,
      testo: 'stipendio',
    );
    DateTime oggi() => DateTime(2026, 12, 10, 9);
    final s = (await ArchivioSpendibile(archivio, orologio: oggi).calcola())!;
    // il deposito non conta; l'affitto del 15 si'; il periodo finisce il 26, prima dello stipendio
    expect(s.saldoCent, 150000);
    expect(s.alProssimoStipendio, isTrue);
    expect(s.fino, DateTime(2026, 12, 26));
    expect(s.giorni, 17);
    expect(s.voci.map((v) => v.nome), ['Affitto']);
    expect(s.speseFisseCent, -60000);
    final piano = (await ArchivioPianoRisparmio(archivio, oggi: oggi).calcola()).piano;
    expect(s.pianoCent, piano.mancanteCent);
    expect(s.spendibileCent, 150000 - 60000 - piano.mancanteCent);
    expect(s.alGiornoCent, s.spendibileCent ~/ 17);
  });

  test('previsione: fascia dalle spese variabili e com\'e\' andata il mese scorso', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 100000,
      dataSaldoIniziale: DateTime(2026, 9, 1),
    );
    // 9 spese da 10 € tra il 10 settembre e il 18 ottobre
    for (var i = 0; i < 9; i++) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 1000,
        data: DateTime(2026, 9 + i ~/ 5, 10 + i),
        descrizione: 'Spesa',
      );
    }
    final (affitto, _) = await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -70000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: conto,
    );
    // a novembre: l'affitto pagato il 15 e una spesa il 20
    await db.execute(
      "INSERT INTO transactions (id, space_id, account_id, data, importo_cent, tipo, stato, descrizione, recurrence_id) "
      "VALUES ('aff-nov', ?, ?, '2026-11-15', -70000, 'uscita', 'registrato', 'Affitto', ?)",
      [personale, conto, affitto],
    );
    await archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: 5000,
      data: DateTime(2026, 11, 20),
      descrizione: 'Spesa',
    );
    final previsione = ArchivioPrevisione(archivio, orologio: () => DateTime(2026, 12, 8, 10));
    final oggi = (await previsione.calcola()).first.previsione;
    expect(oggi.conFascia, isTrue);
    expect(oggi.saldoFinaleBassoCent, lessThan(oggi.saldoFinaleCent));
    expect(oggi.saldoFinaleAltoCent, greaterThanOrEqualTo(oggi.saldoFinaleCent));

    // il 1° novembre: saldo 910 €, affitto da pagare e 1,73 € al giorno di spese
    // variabili (90 € sui 52 giorni dal 10 settembre al 31 ottobre) per i 29 giorni che restano
    final a = (await previsione.accuratezza())!;
    expect(a.mese, DateTime(2026, 11));
    expect(a.previstoCent, 91000 - 70000 - 29 * 173);
    expect(a.realeCent, 91000 - 70000 - 5000);
    expect(a.scartoCent, 16000 - a.previstoCent);
    expect(a.usciteMeseCent, 75000);
    expect(a.dentroLaFascia, isTrue);
    expect(a.scartoSulleUscite, closeTo(a.scartoCent.abs() / 75000, 0.0001));
    // per lo spazio personale e' lo stesso conto
    expect((await previsione.accuratezza(tipoSpazio: 'personale'))!.realeCent, 16000);
    // senza dati nel mese scorso niente confronto
    final prima = ArchivioPrevisione(archivio, orologio: () => DateTime(2026, 9, 20));
    expect(await prima.accuratezza(), isNull);
  });

  test('salute: scadenze dei prossimi 30 giorni e storico del punteggio', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 50000,
      dataSaldoIniziale: DateTime(2026, 8, 1),
    );
    for (final mese in [9, 10, 11]) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(2026, mese, 27),
        descrizione: 'Stipendio',
      );
      await archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: 150000,
        data: DateTime(2026, mese, 3),
        descrizione: 'Spese',
      );
    }
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -70000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 15),
      accountId: conto,
    );
    final consigli = ArchivioConsigli(archivio, oggi: () => DateTime(2026, 12, 10, 9));
    final dati = await consigli.leggiDati();
    // l'affitto del 15 dicembre, non quello del 15 gennaio
    expect(dati.prossimeScadenzeCent, 70000);
    final s = await consigli.salute();
    final copertura = s.indicatori.singleWhere((i) => i.chiave == 'copertura');
    // sul conto 200.000 di saldo: coperto
    expect(copertura.valore, 'Coperte');
    expect(copertura.punti, 5);
    expect(s.indicatori.singleWhere((i) => i.chiave == 'regolarita').valore, '±0%');
    expect(s.indicatori.fold<int>(0, (t, i) => t + i.massimo), 100);
    // il punteggio del mese resta sul dispositivo; con un mese prima si vede la differenza
    expect(await consigli.storicoPunteggio(), {'2026-12': s.punteggio});
    await db.execute('UPDATE impostazioni SET valore = ? WHERE id = ?', [
      '{"2026-11": ${s.punteggio - 7}, "2026-12": ${s.punteggio}}',
      'salute_storico',
    ]);
    final con = await consigli.osservaSaluteConStorico().first;
    expect(con.rispettoAlMeseScorso, 7);
    expect(con.perMese.map((x) => x.$1.month), [11, 12]);
  });

  test(
    'acquisti a rate: proposti dai movimenti, salvati con la fine, contati tra le rate e i debiti',
    () async {
      final personale = await spazioPersonale();
      final conto = await archivio.creaConto(
        spaceId: personale,
        nome: 'Revolut',
        tipo: 'corrente',
        saldoInizialeCent: 100000,
        dataSaldoIniziale: DateTime(2026, 9, 1),
      );
      Future<String> uscita(DateTime data, int cent, String descrizione) => archivio.creaMovimento(
        accountId: conto,
        entrata: false,
        importoCent: cent,
        data: data,
        descrizione: descrizione,
      );
      for (final mese in [9, 10, 11]) {
        await archivio.creaMovimento(
          accountId: conto,
          entrata: true,
          importoCent: 200000,
          data: DateTime(2026, mese, 27),
          descrizione: 'Stipendio',
        );
        await uscita(DateTime(2026, mese, 3), 50000, 'Spese');
      }
      final k1 = await uscita(DateTime(2026, 10, 5), 4990, 'Klarna*ZALANDO');
      final k2 = await uscita(DateTime(2026, 11, 4), 4990, 'Klarna*ZALANDO');
      await uscita(DateTime(2026, 11, 8), 2500, 'Klarna*IKEA'); // un pagamento solo non basta
      await uscita(DateTime(2026, 11, 10), 999, 'PayPal *Spotify');
      final rate = ArchivioRate(archivio, oggi: () => DateTime(2026, 11, 20));
      final proposte = await rate.proposte();
      expect(proposte, hasLength(1));
      final p = proposte.single;
      expect(p.fornitore.nome, 'Klarna');
      expect(p.rataCent, 4990);
      expect(p.pagate, 2);
      expect(p.movimenti, [k1, k2]);
      expect(p.spaceId, personale);
      expect(p.accountId, conto);
      // le rate Klarna non vengono proposte anche come abbonamento
      final scadenze = ArchivioScadenze(
        db,
        utenteId: () => archivio.utenteId(),
        oggi: () => DateTime(2026, 11, 20),
      );
      expect((await scadenze.proposte()).map((x) => x.nome), isNot(contains('Klarna*ZALANDO')));

      final id = await rate.salvaProposta(p);
      final s = (await archivio.scadenze.elenco()).singleWhere((x) => x.id == id);
      expect(s.tipo, 'rata');
      expect(s.nome, 'Klarna · 3 rate');
      expect(s.importoCent, -4990);
      expect(s.inizio, DateTime(2026, 10, 5));
      expect(s.fine, DateTime(2026, 12, 5));
      expect(s.pagamenti, hasLength(2));
      expect(s.note, contains('3 rate da 49,90 €'));
      // i movimenti sono collegati: niente piu' proposte
      expect(await rate.proposte(), isEmpty);
      final quadro = await rate.inCorso();
      expect(quadro.piani.map((x) => x.id), [id]);
      expect(quadro.residuoCent, 4990);
      expect(quadro.rateRimanenti, 1);
      expect(quadro.ultimaRata, DateTime(2026, 12, 5));
      // la rata che resta e' un debito per la salute
      final salute = await ArchivioConsigli(archivio, oggi: () => DateTime(2026, 11, 20)).salute();
      expect(salute.indicatori.singleWhere((i) => i.chiave == 'debiti').valore, '49,90 €');
      // finito il piano, sparisce dal quadro
      expect((await ArchivioRate(archivio, oggi: () => DateTime(2026, 12, 6)).inCorso()).piani, isEmpty);

      // a mano da un movimento: l'IKEA e' la seconda di quattro rate
      final ikea = (await archivio.movimenti().first).singleWhere((m) => m.descrizione == 'Klarna*IKEA');
      final id2 = await rate.creaDaMovimento(ikea, totale: 4, numero: 2);
      final s2 = (await archivio.scadenze.elenco()).singleWhere((x) => x.id == id2);
      expect(s2.nome, 'Klarna · 4 rate');
      expect(s2.inizio, DateTime(2026, 10, 8));
      expect(s2.fine, DateTime(2027, 1, 8));
      expect(s2.pagamenti, [DateTime(2026, 11, 8)]);
      final quadro2 = await rate.inCorso();
      expect(quadro2.piani.map((x) => x.id), [id, id2]);
      expect(quadro2.residuoCent, 4990 + 2 * 2500);
    },
  );

  test('budget: dove vanno le entrate di un mese normale e spese senza limite', () async {
    final personale = await spazioPersonale();
    final conto = await archivio.creaConto(
      spaceId: personale,
      nome: 'Revolut',
      tipo: 'corrente',
      saldoInizialeCent: 200000,
      dataSaldoIniziale: DateTime(2026, 6, 1),
    );
    for (var m = 6; m <= 11; m++) {
      await archivio.creaMovimento(
        accountId: conto,
        entrata: true,
        importoCent: 200000,
        data: DateTime(2026, m, 27),
        descrizione: 'Stipendio',
      );
    }
    for (final (chiave, parent, livello) in [
      ('spesa.casa', null, 1),
      ('spesa.casa.abitazione', 'spesa.casa', 2),
      ('spesa.casa.abitazione.affitto', 'spesa.casa.abitazione', 3),
      ('spesa.svago', null, 1),
      ('spesa.svago.ristoranti', 'spesa.svago', 2),
      ('spesa.svago.shopping', 'spesa.svago', 2),
    ]) {
      await db.execute(
        'INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)',
        [idCategoria(chiave), parent == null ? null : idCategoria(parent), livello, 'spesa', chiave, chiave],
      );
    }
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'affitto',
      nome: 'Affitto',
      importoCent: -70000,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 1),
      accountId: conto,
      categoryId: idCategoria('spesa.casa.abitazione.affitto'),
    );
    await archivio.scadenze.salva(
      spaceId: personale,
      tipo: 'abbonamento',
      nome: 'Netflix',
      importoCent: -1299,
      importoStimato: false,
      frequenza: Frequenza.mensile,
      inizio: DateTime(2026, 1, 5),
      accountId: conto,
    );
    Future<void> uscita(DateTime data, int cent, String chiave) => archivio.creaMovimento(
      accountId: conto,
      entrata: false,
      importoCent: cent,
      data: data,
      descrizione: chiave,
      categoryId: idCategoria(chiave),
    );
    await uscita(DateTime(2026, 12, 2), 15000, 'spesa.svago.shopping');
    await uscita(DateTime(2026, 12, 4), 8000, 'spesa.svago.ristoranti');
    final piani = ArchivioPiani(archivio, oggi: () => DateTime(2026, 12, 10));
    await piani.impostaLimite(
      spaceId: personale,
      categoryId: idCategoria('spesa.svago.ristoranti'),
      importoCent: 30000,
    );
    // 1.200 € entro fine novembre 2027: 100 € al mese
    await piani.salvaObiettivo(
      spaceId: personale,
      nome: 'Vacanza',
      importoCent: 120000,
      scadenza: DateTime(2027, 11, 30),
    );

    final a = await piani.assegnazione(personale);
    expect(a.mese.entrateCent, 200000);
    expect(a.fisse.map((s) => s.nome), unorderedEquals(['Affitto', 'Netflix']));
    expect(a.mese.fisseCent, 71299);
    expect(a.mese.limitiCent, 30000);
    expect(a.obiettiviCent, 10000);
    expect(a.viaggiCent, 0);
    expect(a.mese.accantonamentiCent, 10000);
    expect(a.mese.nonAssegnatoCent, 200000 - 71299 - 30000 - 10000);
    expect(a.mese.inEccesso, isFalse);
    expect(a.riportoCent, 0);
    final senza = await piani.senzaLimite(personale);
    expect(senza.map((x) => (x.$1.chiave, x.$2)), [('spesa.svago.shopping', 15000)]);

    // con un limite su tutta la casa l'affitto sta nel limite, non tra le fisse
    await piani.impostaLimite(spaceId: personale, categoryId: idCategoria('spesa.casa'), importoCent: 80000);
    final b = await piani.assegnazione(personale);
    expect(b.fisse.map((s) => s.nome), ['Netflix']);
    expect(b.mese.fisseCent, 1299);
    expect(b.mese.limitiCent, 110000);
    // assegnato piu' di quanto entra
    await piani.impostaLimite(
      spaceId: personale,
      categoryId: idCategoria('spesa.svago.shopping'),
      importoCent: 100000,
    );
    expect((await piani.assegnazione(personale)).mese.inEccesso, isTrue);
    expect(await piani.senzaLimite(personale), isEmpty);
  });

  test(
    'fondo emergenza su misura: risposte salvate, salute e piano con i mesi su misura, tasso del deposito',
    () async {
      final personale = await spazioPersonale();
      // sul conto 2.000 + 3 x (2.000 - 1.000) = 5.000 €: 5 mesi di spese
      final conto = await archivio.creaConto(
        spaceId: personale,
        nome: 'Conto',
        tipo: 'corrente',
        saldoInizialeCent: 200000,
        dataSaldoIniziale: DateTime(2026, 8, 1),
      );
      for (final mese in [9, 10, 11]) {
        await archivio.creaMovimento(
          accountId: conto,
          entrata: true,
          importoCent: 200000,
          data: DateTime(2026, mese, 27),
          descrizione: 'Stipendio',
        );
        // dal giorno 2: un primo mese che comincia dal 4 in poi conterebbe come parziale
        await archivio.creaMovimento(
          accountId: conto,
          entrata: false,
          importoCent: 100000,
          data: DateTime(2026, mese, 2),
          descrizione: 'Spese',
        );
      }
      final consigli = ArchivioConsigli(archivio, oggi: () => DateTime(2026, 12, 10));
      // senza risposte: consiglio generico, 6 mesi
      var salute = await consigli.salute();
      expect(salute.fondo.mesiObiettivo, 6);
      expect(salute.fondo.suMisura, isFalse);
      expect(salute.variabilitaEntrate, 0);
      expect(await archivio.fondoEmergenza.mesiScelti(), isNull);
      expect((await archivio.pianoRisparmio.calcola()).piano.mesiFondo, IntensitaRisparmio.forte.mesiFondo);

      // entrate non garantite e un reddito solo: 3 + 3 + 1 = 7 mesi, dappertutto
      await archivio.fondoEmergenza.salvaProfilo(const ProfiloFondo(lavoroStabile: false, dueRedditi: false));
      expect((await archivio.fondoEmergenza.profilo()).lavoroStabile, isFalse);
      expect(await archivio.fondoEmergenza.mesiScelti(), 7);
      salute = await consigli.salute();
      expect(salute.fondo.mesiObiettivo, 7);
      expect(salute.fondo.suMisura, isTrue);
      expect(salute.fondo.obiettivoCent, salute.fondo.speseMensiliCent * 7);
      expect(salute.indicatori.singleWhere((i) => i.chiave == 'fondo').spiegazione, contains('7 mesi'));
      final piani = await archivio.pianoRisparmio.calcola();
      for (final p in piani.perIntensita.values) {
        expect(p.mesiFondo, 7);
      }
      final c = await consigli.calcola();
      final fondo = c.where((x) => x.tipo == 'fondo_emergenza').single;
      expect(fondo.titolo, contains('per te ne servono 7'));
      // azzerate le risposte si torna al generico
      await archivio.fondoEmergenza.salvaProfilo(const ProfiloFondo());
      expect(await archivio.fondoEmergenza.mesiScelti(), isNull);
      expect((await consigli.salute()).fondo.mesiObiettivo, 6);

      // tasso migliore tra i depositi: nessuno, poi il Metal al 2,50%
      expect(await archivio.interessiDeposito.tassoMigliore(), (0.0, 'nessun conto deposito'));
      final deposito = await archivio.creaConto(
        spaceId: personale,
        nome: 'Deposito',
        tipo: 'risparmio',
        saldoInizialeCent: 1000000,
        dataSaldoIniziale: DateTime(2026, 11, 1),
      );
      await archivio.interessiDeposito.salva(
        deposito,
        const ImpostazioniInteressi(piano: PianoRevolut.metal),
      );
      expect(await archivio.interessiDeposito.tassoMigliore(), (2.5, 'conto Deposito'));
    },
  );
}

/// Raccoglie quello che l'app manderebbe al widget della Home.
class SchermoFinto implements SchermoWidget {
  final _arrivati = <DatiWidget>[];
  final _attese = <(bool Function(DatiWidget), Completer<DatiWidget>)>[];

  @override
  Future<void> mostra(DatiWidget dati) async {
    _arrivati.add(dati);
    for (final a in [..._attese]) {
      if (a.$1(dati)) {
        _attese.remove(a);
        a.$2.complete(dati);
      }
    }
  }

  /// Il primo dato (gia' arrivato o in arrivo) che rispetta [dove].
  Future<DatiWidget> prossimo({bool Function(DatiWidget)? dove}) {
    final prova = dove ?? (_) => true;
    for (final d in _arrivati) {
      if (prova(d)) {
        _arrivati.clear();
        return Future.value(d);
      }
    }
    _arrivati.clear();
    final c = Completer<DatiWidget>();
    _attese.add((prova, c));
    return c.future.timeout(const Duration(seconds: 10));
  }
}

/// Uno stato della sincronizzazione costruito a mano per i test (PowerSync non
/// offre un costruttore pubblico: il copyWith e' deprecato).
// ignore: invalid_use_of_internal_member
SyncStatus statoFinto({bool connected = false, Object? uploadError, Object? downloadError}) => SyncStatus(
  connected: connected,
  connecting: false,
  lastSyncedAt: null,
  downloadProgress: null,
  downloading: false,
  uploading: false,
  downloadError: downloadError,
  uploadError: uploadError,
  priorityStatusEntries: const [],
  streamSubscriptions: null,
  lastAppliedCheckpoint: null,
);

/// Tabella "segnalazioni" finta: tiene le righe o lancia [errore].
class ScrittoreSegnalazioniFinto implements ScrittoreSegnalazioni {
  final righe = <Map<String, dynamic>>[];
  Object? errore;

  @override
  Future<void> inserisci(Map<String, dynamic> riga) async {
    if (errore != null) throw errore!;
    righe.add(riga);
  }
}
