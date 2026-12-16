import 'aiuti/tutto_archivio.dart';

void main() {
  preparaBanco();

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

  test('cambi BCE: scaricati una volta, salvati, riusati per sei ore, offline quelli vecchi', () async {
    const xml90 =
        '<Cube><Cube time="2026-12-09"><Cube currency="USD" rate="1.0790"/></Cube>'
        '<Cube time="2026-12-08"><Cube currency="USD" rate="1.0700"/><Cube currency="GBP" rate="0.84"/></Cube></Cube>';
    const xmlOggi = '<Cube><Cube time="2026-12-10"><Cube currency="USD" rate="1.0812"/></Cube></Cube>';
    final richieste = <String>[];
    var adesso = DateTime(2026, 12, 10, 17);
    String? risposta = xml90;
    String? riserva; // Frankfurter, se la BCE non risponde
    final cambi = ArchivioCambi(
      archivio,
      oggi: () => adesso,
      scarica: (url) async {
        richieste.add(url.path.split('/').last);
        return url.host == 'www.ecb.europa.eu' ? risposta : riserva;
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
    // offline: restano quelli salvati (provate la BCE e la riserva), e non si riprova per dieci minuti
    adesso = DateTime(2026, 12, 12, 9);
    risposta = null;
    expect((await cambi.tabella())!.giorni, 3);
    expect(richieste.sublist(2), ['eurofxref-daily.xml', '2026-12-10..']);
    expect((await cambi.tabella())!.giorni, 3);
    expect(richieste, hasLength(4));
    // ma se l'utente preme "Usa il cambio BCE di oggi" si riprova subito
    expect((await cambi.tabella(forza: true))!.giorni, 3);
    expect(richieste, hasLength(6));
    adesso = DateTime(2026, 12, 12, 9, 11);
    risposta = 'non e\' xml';
    expect((await cambi.tabella())!.giorni, 3); // file rotto: si tengono i vecchi
    expect(richieste, hasLength(8));
    // la BCE rifiuta l'app ma la riserva risponde: dal giorno dopo l'ultimo salvato
    adesso = DateTime(2026, 12, 12, 9, 22);
    risposta = null;
    riserva =
        '{"amount":1.0,"base":"EUR","start_date":"2026-12-10","end_date":"2026-12-11",'
        '"rates":{"2026-12-10":{"USD":1.0812},"2026-12-11":{"USD":1.09,"JPY":168.45}}}';
    final t3 = (await cambi.tabella())!;
    expect(richieste.last, '2026-12-10..');
    expect(t3.giorni, 4);
    expect(t3.quotazione('JPY', data: adesso), (168.45, DateTime(2026, 12, 11)));
    expect((await cambi.salvata())!.tasso('USD', data: adesso), 1.09);
    expect(descriviCambio(1.0812, DateTime(2026, 12, 10), 'USD'), '1 € = 1,0812 USD (BCE 10/12)');
    expect(testoCambio(168.45), '168,45');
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
      messaggioErrore(const AuthApiException('Invalid Refresh Token: Refresh Token Not Found', statusCode: '400')),
      testoSessioneScaduta,
    );
    expect(
      messaggioErrore(const AuthApiException('For security purposes, you can only request this after 42 seconds.')),
      testoTroppeRichieste,
    );
    expect(messaggioErrore(const PostgrestException(message: 'JWT expired', code: 'PGRST301')), testoSessioneScaduta);
    expect(messaggioErrore(const PostgrestException(message: 'denied', code: '42501')), 'Operazione non permessa.');
    expect(messaggioErrore(const PostgrestException(message: 'Invito non valido', code: 'P0001')), 'Invito non valido');
    expect(messaggioErrore(const StorageException('Object not found', statusCode: '404')), contains('non c\'è più'));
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
    final scontrini = ArchivioScontrini(db, cartella: Directory('${cartella.path}/scontrini_rete'), remoto: remoto);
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
    expect(testo, startsWith('Segnalazione da Contadue versione 94'));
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
      Registro.errore('Aggiornamento dalla banca non riuscito', Exception('ClientException: Connection refused'));
    }
    expect(Registro.voci.map((v) => (v.messaggio, v.grave)), [('Senza connessione: Errore imprevisto', false)]);
    expect(Registro.erroriRecenti(), 0);
    expect(erroreDiRete(StateError('Bad state: nessuno spazio')), isFalse);
    // gli errori veri restano errori
    Registro.errore('Errore imprevisto', StateError('qualcosa si e\' rotto'));
    expect(Registro.erroriRecenti(), 1);
  });

  test('registro degli errori: righe salvate su file, riletta all\'avvio, rapporto, limite e svuota', () async {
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
    expect(testo, startsWith('Contadue versione 38'));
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
  });
}
