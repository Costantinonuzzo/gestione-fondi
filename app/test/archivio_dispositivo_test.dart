import 'aiuti/tutto_archivio.dart';

void main() {
  preparaBanco();

  test('promemoria: preavviso salvato, avvisi su Windows senza ripetizioni, programmati su Android', () async {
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
    expect(valoriPerServer('recurrences', {'giorni_preavviso': riga['giorni_preavviso']})['giorni_preavviso'], [7, 1]);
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
    expect(android.programmate.map((p) => p.quando).take(2), [DateTime(2027, 1, 3, 9), DateTime(2027, 1, 9, 9)]);

    // spenti: niente programmato
    await archivio.promemoria.impostaAttivi(false);
    expect(await archivio.promemoria.attivi(), isFalse);
    await gestoreAndroid.aggiorna();
    expect(android.programmate, isEmpty);
    await archivio.promemoria.impostaAttivi(true);
    await archivio.promemoria.impostaOra(20);
    await gestoreAndroid.aggiorna();
    expect(android.programmate.first.quando, DateTime(2027, 1, 3, 20));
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

  test('backup completo e ripristino in un account nuovo', () async {
    final personale = await spazioPersonale();
    final coppia = await archivio.creaSpazioCondiviso('Coppia');
    final cointestato = await archivio.creaConto(spaceId: coppia, nome: 'Revolut cointestato', tipo: 'corrente');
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
    final s = await scontrini.aggiungi(spaceId: personale, transactionId: pizza.id, byte: foto, estensione: 'jpg');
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
    await movimento('2025-08-01', 1000, 'Reso farmacia', [('spesa.salute.farmacia.farmaci', 1000)], tipo: 'rimborso');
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
    final elenco = utf8.decode(leggiZip(contenuto['Spese_detraibili_2025.xlsx']!)['xl/worksheets/sheet2.xml']!);
    expect(
      elenco,
      contains('scontrini/2025-06-10 Clinica Fido Gatto.pdf, scontrini/2025-06-10 Clinica Fido Gatto (2).pdf'),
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
    Future<AnalisiConsumi> consumi() => archivio.consumi(gas, unita: 'Smc', oggi: () => DateTime(2026, 6, 1)).first;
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
      archivio.aggiungiLettura(spaceId: spazio, recurrenceId: gas, data: DateTime(2026), lettura: -1, unita: 'Smc'),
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
  test('widget della Home: saldo dei conti, spesa del mese, prossima scadenza, importi nascosti col PIN', () async {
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
    await archivio.creaConto(spaceId: spazio, nome: 'Casa', tipo: 'investimenti', saldoInizialeCent: 9000000);
    await archivio.creaMovimento(accountId: conto, entrata: false, importoCent: 2500, data: oggi, descrizione: 'Spesa');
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
    final aggiorna = AggiornaWidget(archivio, schermo: schermo, attesa: const Duration(milliseconds: 10))..avvia();
    await schermo.prossimo();
    await archivio.creaMovimento(accountId: conto, entrata: false, importoCent: 500, data: oggi, descrizione: 'Caffè');
    final dopo = await schermo.prossimo(dove: (x) => x.speso.endsWith(formattaEuro(3000)));
    expect(dopo.saldo, formattaEuro(100000 - 2500 + 10000 - 1000 - 500));

    // con il PIN gli importi non compaiono sulla Home
    await db.execute("INSERT INTO impostazioni (id, valore) VALUES ('blocco_pin', 'x')");
    final nascosto = await schermo.prossimo(dove: (x) => x.nascosto);
    expect(nascosto.saldo, isNot(contains('€')));
    expect(nascosto.speso, contains('PIN'));
    await aggiorna.ferma();
  });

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
}
