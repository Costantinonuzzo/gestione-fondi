import 'aiuti/tutto_archivio.dart';

void main() {
  preparaBanco();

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
    Future<String> mov(String conto, String spazio, String data, int cent, String tipo, String descrizione) async {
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
    final patrimonio = await archivio.patrimonio.andamento(dal: DateTime(2026, 11, 1), al: DateTime(2026, 12, 8)).first;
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
      await mov(mio, personale, data, cent, 'entrata', 'AZIENDA ESEMPIO SPA', categoria: 'entrata.lavoro.stipendio');
    }
    await mov(mio, personale, '2026-11-05', 5000, 'entrata', 'Regalo');
    await mov(mio, personale, '2026-08-27', 999999, 'entrata', 'Troppo vecchio', categoria: 'entrata.lavoro.stipendio');
    expect(await archivio.coppia.redditoMedioMensile(oggi: DateTime(2026, 12, 3)), 190000);
    expect(await archivio.coppia.redditoMedioMensile(oggi: DateTime(2026, 6, 3)), isNull);

    await mov(comune, coppia, '2026-11-01', 100000, 'entrata', 'MARIO ROSSI');
    await mov(comune, coppia, '2026-11-01', 60000, 'entrata', 'ANNA BIANCHI');
    await mov(comune, coppia, '2026-11-03', -8000, 'uscita', 'Esselunga', categoria: 'spesa.alimentari.supermercato');
    await mov(comune, coppia, '2026-11-10', -2000, 'uscita', 'Edicola');
    await mov(comune, coppia, '2026-10-15', -5000, 'uscita', 'Coop', categoria: 'spesa.alimentari.supermercato');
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
  test('spese di coppia automatiche: regole per categoria, scadenza e testo, una volta per movimento', () async {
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
        await tx.execute("INSERT INTO categories (id, parent_id, livello, tipo, nome) VALUES (?, ?, ?, 'spesa', ?)", [
          id,
          parent,
          livello,
          nome,
        ]);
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

    await archivio.coppia.salvaRegola(spaceId: coppia, nome: 'Casa', categoryId: 'casa', dal: DateTime(2026, 12, 1));
    await archivio.coppia.salvaRegola(spaceId: coppia, nome: 'Luce', recurrenceId: luce, dal: DateTime(2026, 12, 1));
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
      voci.every((v) => v['tipo'] == 'spesa_condivisa' && v['user_id'] == utente && v['space_id'] == coppia),
      isTrue,
    );
    expect({for (final v in voci) v['transaction_id']: v['importo_cent']}[affitto], 65000);
    expect(voci.map((v) => v['transaction_id']), isNot(contains(vecchio)));
    expect(voci.map((v) => v['transaction_id']), isNot(contains(cinema)));

    // contano nel bilancio di coppia
    final dati = (await archivio.coppia.calcola())!;
    expect(dati.bilancio.messoDa(utente), 65000 + 8540 + 9000);

    // una voce tolta a mano non torna
    final idAffitto = (await db.get('SELECT id FROM split_entries WHERE transaction_id = ?', [affitto]))['id'];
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
    expect(await db.getOptional('SELECT 1 FROM split_entries WHERE transaction_id = ?', [nuova]), isNotNull);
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
    await amici.aggiungi(spaceId: personale, persona: 'Sara', importoCent: -2500, data: DateTime(2026, 12, 6));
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
    final gestore = GestoreAvvisi(archivio, canale, pronto: () => true, oggi: () => DateTime(2026, 12, 12, 10));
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
}
