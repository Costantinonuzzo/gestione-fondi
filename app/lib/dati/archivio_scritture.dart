part of 'archivio.dart';

/// Scritture dell'archivio: spazi, categorie, import, banca e regole.
extension ScrittureArchivio on Archivio {
  // -------------------------------------------------------------- scritture

  /// Crea uno spazio condiviso; sul server il creatore diventa owner.
  Future<String> creaSpazioCondiviso(String nome) async {
    final id = _uuid.v4();
    await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, ?, 'condiviso', ?)", [
      id,
      nome,
      _utente,
    ]);
    return id;
  }

  Future<String> creaConto({
    required String spaceId,
    required String nome,
    required String tipo,
    String? istituto,
    int saldoInizialeCent = 0,
    DateTime? dataSaldoIniziale,
    String? contoPadreId,
  }) async {
    final id = _uuid.v4();
    await db.execute(
      'INSERT INTO accounts (id, space_id, nome, tipo, istituto, saldo_iniziale_cent, '
      'data_saldo_iniziale, conto_padre_id, created_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        spaceId,
        nome,
        tipo,
        istituto,
        saldoInizialeCent,
        _data(dataSaldoIniziale ?? DateTime.now()),
        contoPadreId,
        _utente,
      ],
    );
    return id;
  }

  /// Salva un estratto Revolut nei conti scelti per ogni prodotto.
  /// I movimenti gia' importati vengono saltati. Per un conto ancora senza
  /// movimenti il saldo di partenza viene preso dall'estratto, cosi' il saldo
  /// nell'app coincide con quello della banca.
  /// [formato]: 'revolut_csv' o 'csv_generico' (estratti di altre banche).
  Future<EsitoSalvataggio> importaRevolut({
    required EsitoImportRevolut esito,
    required Map<ProdottoRevolut, String> contoPerProdotto,
    required String nomeFile,
    String formato = 'revolut_csv',
  }) => _importa(
    esito: esito,
    contoPerProdotto: contoPerProdotto,
    nomeFile: nomeFile,
    formato: formato,
    saldoIniziale: (prodotto) => saldoPartenza(esito, prodotto),
  );

  /// Salva nel conto collegato i movimenti letti dalla banca (PSD2), con le
  /// stesse regole, scadenze e controlli dei doppioni dell'estratto conto.
  /// Se il conto e' ancora vuoto, il saldo di partenza fa coincidere il saldo
  /// nell'app con [saldoBancaCent] (il saldo dei soli movimenti contabilizzati).
  ///
  /// [inAttesa]: i movimenti che la banca non ha ancora contabilizzato
  /// ([leggiMovimentiInAttesa]). Come su Revolut contano subito nel saldo;
  /// quando la banca li contabilizza diventano definitivi (con categorie ed
  /// etichette gia' date), se spariscono vengono tolti e i soldi rientrano.
  Future<EsitoSalvataggio> importaDaBanca({
    required EsitoImportRevolut esito,
    required String accountId,
    required String nomeBanca,
    int? saldoBancaCent,
    EsitoImportRevolut? inAttesa,
    DateTime? oggi,
  }) => _importa(
    esito: esito,
    contoPerProdotto: {ProdottoRevolut.corrente: accountId},
    nomeFile: 'Collegamento $nomeBanca',
    formato: 'psd2',
    attese: inAttesa == null ? null : (accountId: accountId, esito: inAttesa),
    saldoIniziale: (_) => saldoBancaCent == null
        ? saldoPartenza(esito, ProdottoRevolut.corrente)
        : saldoPartenzaBanca(esito, saldoBancaCent, oggi: oggi ?? DateTime.now()),
  );

  /// Toglie dal conto i movimenti arrivati dal collegamento con la banca, con le
  /// loro gambe sui Contanti o sui salvadanai e le correzioni "Allineamento al
  /// saldo della banca": serve quando il collegamento ha letto il conto
  /// sbagliato (per esempio quello di un'altra persona). I movimenti scritti a
  /// mano o arrivati da un estratto conto restano. Restituisce quanti ne ha tolti.
  Future<int> togliMovimentiBanca(String accountId) => db.writeTransaction((tx) async {
    final righe = await tx.getAll(
      '''
      SELECT t.id, t.giroconto_id FROM transactions t
      WHERE t.account_id = ? AND t.deleted_at IS NULL AND (
        t.import_batch_id IN (SELECT b.id FROM import_batches b WHERE b.formato = 'psd2')
        OR (t.tipo = 'giroconto' AND t.giroconto_id IS NULL AND t.descrizione = ?))
      ''',
      [accountId, descrizioneAllineamentoBanca],
    );
    final ids = {for (final r in righe) r['id'] as String};
    final tolti = ids.length;
    for (final r in righe) {
      final g = r['giroconto_id'];
      if (g == null) continue;
      final gambe = await tx.getAll(
        'SELECT id FROM transactions WHERE giroconto_id = ? AND deleted_at IS NULL '
        'AND import_hash IS NULL AND import_batch_id IS NULL',
        [g],
      );
      ids.addAll([for (final x in gambe) x['id'] as String]);
    }
    if (ids.isNotEmpty) await _cancellaMovimenti(tx.execute, ids);
    return tolti;
  });

  /// Il conto non si legge piu' dalla banca (scollegato): le voci in attesa
  /// restano come movimenti normali, perche' quasi sempre vengono contabilizzate
  /// e nessuno le toglierebbe piu'. Se il conto si ricollega, la banca le
  /// riconosce dal riferimento e non crea doppioni.
  Future<void> confermaInAttesa(String accountId) => db.execute(
    '''
    UPDATE transactions SET import_hash = substr(import_hash, ${prefissoInAttesa.length + 1})
    WHERE account_id = ? AND deleted_at IS NULL AND import_hash LIKE '$prefissoInAttesa%'
      AND NOT EXISTS (
        SELECT 1 FROM transactions x
        WHERE x.account_id = transactions.account_id AND x.deleted_at IS NULL
          AND x.import_hash = substr(transactions.import_hash, ${prefissoInAttesa.length + 1}))
    ''',
    [accountId],
  );

  /// Movimenti arrivati da un estratto conto (non dalla banca), per conto:
  /// tutti e quelli dal giorno [dal] in poi.
  Stream<Map<String, ({int tutti, int recenti})>> movimentiDaEstratto({required DateTime dal}) => db
      .watch(
        '''
        SELECT t.account_id, COUNT(*) AS tutti, SUM(CASE WHEN t.data >= ? THEN 1 ELSE 0 END) AS recenti
        FROM transactions t JOIN import_batches b ON b.id = t.import_batch_id
        WHERE t.deleted_at IS NULL AND b.formato <> 'psd2'
        GROUP BY t.account_id
        ''',
        parameters: [_giorno(dal)],
      )
      .map(
        (r) => {
          for (final x in r)
            x['account_id'] as String: (tutti: x['tutti'] as int, recenti: (x['recenti'] as int?) ?? 0),
        },
      );

  /// Sostituisce i movimenti dell'estratto conto di un conto collegato con
  /// quelli letti dalla banca ([esito], dal giorno [dal]). Con [tutto] toglie
  /// l'intero estratto, altrimenti solo i movimenti dal giorno [dal], quelli che
  /// la banca puo' fornire. Il movimento della banca uguale a uno tolto (stesso
  /// importo, date vicine) ne prende tipo, categorie, etichette, scontrini,
  /// scadenza e voci di coppia. Infine il saldo dell'app diventa [saldoBancaCent].
  Future<EsitoSostituzione> sostituisciEstratto({
    required String accountId,
    required EsitoImportRevolut esito,
    required String nomeBanca,
    required DateTime dal,
    required bool tutto,
    int? saldoBancaCent,
    EsitoImportRevolut? inAttesa,
    DateTime? oggi,
  }) async {
    final giorno = oggi ?? DateTime.now();
    final vecchi = await db.getAll(
      '''
      SELECT t.id, t.data, t.importo_cent, t.tipo, t.recurrence_id, t.pagato_da, t.note,
             t.giroconto_id, t.rimborso_di
      FROM transactions t JOIN import_batches b ON b.id = t.import_batch_id
      WHERE t.account_id = ? AND t.deleted_at IS NULL AND b.formato <> 'psd2'
        ${tutto ? '' : 'AND t.data >= ?'}
      ORDER BY t.data
      ''',
      [accountId, if (!tutto) _giorno(dal)],
    );
    final togli = {for (final v in vecchi) v['id'] as String};
    final splitVecchi = <String, List<Map<String, Object?>>>{};
    for (final pezzo in _aPezzi(togli.toList())) {
      final righe = await db.getAll(
        'SELECT transaction_id, category_id, importo_cent, note FROM transaction_splits '
        'WHERE deleted_at IS NULL AND transaction_id IN (${List.filled(pezzo.length, '?').join(', ')})',
        pezzo,
      );
      for (final r in righe) {
        (splitVecchi[r['transaction_id'] as String] ??= []).add(r);
      }
    }

    final passaggi = <String, String>{}; // movimento tolto -> movimento della banca
    PianoImport ritocca(PianoImport piano) {
      DateTime data(Object? d) => DateTime.parse(d as String);
      final abbinati = abbinaMovimenti(
        [for (final v in vecchi) (data: data(v['data']), importoCent: v['importo_cent'] as int)],
        [
          for (final n in piano.movimenti)
            (data: data(n.valori['data']), importoCent: n.valori['importo_cent'] as int),
        ],
      );
      final righe = <RigaMovimento>[];
      for (var i = 0; i < piano.movimenti.length; i++) {
        final n = piano.movimenti[i];
        final j = abbinati[i];
        if (j == null) {
          righe.add(n);
          continue;
        }
        final v = vecchi[j];
        final id = n.valori['id'] as String;
        passaggi[v['id'] as String] = id;
        final valori = {...n.valori, 'tipo': v['tipo']};
        for (final c in ['recurrence_id', 'pagato_da', 'giroconto_id', 'rimborso_di']) {
          if (v[c] != null) valori[c] = v[c];
        }
        if (valori['note'] == null && v['note'] != null) valori['note'] = v['note'];
        righe.add(
          RigaMovimento(valori, [
            for (final s in splitVecchi[v['id']] ?? const <Map<String, Object?>>[])
              {
                'id': _uuid.v4(),
                'space_id': n.valori['space_id'],
                'transaction_id': id,
                'category_id': s['category_id'],
                'importo_cent': s['importo_cent'],
                if (s['note'] != null) 'note': s['note'],
              },
          ]),
        );
      }
      return PianoImport(
        piano.batch,
        righe,
        piano.giaPresenti,
        piano.senzaConto,
        categorizzatiDaRegole: piano.categorizzatiDaRegole,
      );
    }

    var saldoAllineato = false;
    final salvataggio = await _importa(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: accountId},
      nomeFile: 'Collegamento $nomeBanca',
      formato: 'psd2',
      togli: togli,
      ritocca: ritocca,
      attese: inAttesa == null ? null : (accountId: accountId, esito: inAttesa),
      saldoIniziale: (_) => saldoBancaCent == null
          ? saldoPartenza(esito, ProdottoRevolut.corrente)
          : saldoPartenzaBanca(esito, saldoBancaCent, oggi: giorno),
      dopo: (esegui, leggi, saldoImpostato) async {
        for (final e in passaggi.entries) {
          await esegui(
            'UPDATE attachments SET transaction_id = ? WHERE transaction_id = ? AND deleted_at IS NULL',
            [e.value, e.key],
          );
          await esegui(
            'UPDATE split_entries SET transaction_id = ? WHERE transaction_id = ? AND deleted_at IS NULL',
            [e.value, e.key],
          );
          await esegui(
            'UPDATE transactions SET rimborso_di = ? WHERE rimborso_di = ? AND deleted_at IS NULL',
            [e.value, e.key],
          );
          final etichette = await leggi(
            'SELECT space_id, tag_id FROM transaction_tags WHERE transaction_id = ?',
            [e.key],
          );
          for (final t in etichette) {
            await esegui(
              'INSERT INTO transaction_tags (id, space_id, transaction_id, tag_id) VALUES (?, ?, ?, ?)',
              [_uuid.v4(), t['space_id'], e.value, t['tag_id']],
            );
          }
          await esegui('DELETE FROM transaction_tags WHERE transaction_id = ?', [e.key]);
        }
        if (saldoBancaCent == null || saldoImpostato) return;
        // saldo dell'app = saldo della banca, partendo dal primo movimento rimasto se serve
        final conto = (await leggi(
          'SELECT saldo_iniziale_cent, data_saldo_iniziale FROM accounts WHERE id = ?',
          [accountId],
        )).single;
        final primo =
            (await leggi(
                  'SELECT MIN(data) AS d FROM transactions WHERE account_id = ? AND deleted_at IS NULL',
                  [accountId],
                )).single['d']
                as String?;
        final attuale = conto['data_saldo_iniziale'] as String?;
        final String data;
        if (tutto || attuale == null) {
          data = primo ?? _giorno(giorno);
        } else {
          data = primo != null && primo.compareTo(attuale) < 0 ? primo : attuale;
        }
        // [saldoBancaCent] e' il saldo dei soli contabilizzati: le voci in attesa si aggiungono
        final somma =
            (await leggi(
                  "SELECT COALESCE(SUM(importo_cent), 0) AS s FROM transactions "
                  "WHERE account_id = ? AND deleted_at IS NULL AND stato = 'registrato' AND data >= ? "
                  "AND COALESCE(import_hash, '') NOT LIKE '$prefissoInAttesa%'",
                  [accountId, data],
                )).single['s']
                as int;
        final saldo = saldoBancaCent - somma;
        if (saldo != conto['saldo_iniziale_cent'] || data != attuale) {
          await esegui('UPDATE accounts SET saldo_iniziale_cent = ?, data_saldo_iniziale = ? WHERE id = ?', [
            saldo,
            data,
            accountId,
          ]);
          saldoAllineato = true;
        }
      },
    );
    return EsitoSostituzione(
      tolti: togli.length,
      abbinati: passaggi.length,
      salvataggio: salvataggio,
      saldoAllineato: saldoAllineato || salvataggio.saldiImpostati > 0,
    );
  }

  /// [togli]: movimenti da cancellare nella stessa transazione (non contano come doppioni);
  /// [ritocca]: modifica il piano prima di scriverlo; [dopo]: altre scritture, nella stessa transazione.
  /// [attese]: i movimenti in attesa appena letti dalla banca per quel conto (vedi [importaDaBanca]).
  Future<EsitoSalvataggio> _importa({
    required EsitoImportRevolut esito,
    required Map<ProdottoRevolut, String> contoPerProdotto,
    required String nomeFile,
    required SaldoPartenza? Function(ProdottoRevolut) saldoIniziale,
    String formato = 'revolut_csv',
    Set<String> togli = const {},
    PianoImport Function(PianoImport piano)? ritocca,
    Future<void> Function(_Esegui esegui, _Leggi leggi, bool saldoImpostato)? dopo,
    ({String accountId, EsitoImportRevolut esito})? attese,
  }) async {
    final utente = _utente;
    final riconcilia = attese == null
        ? null
        : await _RiconciliaAttese.leggi(db, attese.accountId, attese.esito, esito);
    final ids = contoPerProdotto.values.toSet().toList();
    final List<Map<String, Object?>> righe = ids.isEmpty
        ? const []
        : await db.getAll('''
            SELECT a.id, a.space_id, s.tipo AS tipo_spazio,
                   (SELECT COUNT(*) FROM transactions t
                     WHERE t.account_id = a.id AND t.deleted_at IS NULL) AS movimenti
            FROM accounts a JOIN spaces s ON s.id = a.space_id
            WHERE a.id IN (${List.filled(ids.length, '?').join(', ')})
          ''', ids);
    final info = {for (final r in righe) r['id'] as String: r};
    final tolti = <String, int>{};
    for (final pezzo in _aPezzi(togli.toList())) {
      final t = await db.getAll(
        'SELECT account_id, COUNT(*) AS n FROM transactions '
        'WHERE deleted_at IS NULL AND id IN (${List.filled(pezzo.length, '?').join(', ')}) GROUP BY account_id',
        pezzo,
      );
      for (final r in t) {
        tolti[r['account_id'] as String] = (tolti[r['account_id']] ?? 0) + (r['n'] as int);
      }
    }

    final destinazioni = <ProdottoRevolut, DestinazioneConto>{
      for (final e in contoPerProdotto.entries)
        if (info[e.value] case final r?)
          e.key: DestinazioneConto(accountId: e.value, spaceId: r['space_id'] as String),
    };
    final piano = pianificaImport(
      esito: riconcilia == null ? esito : riconcilia.conAttese(esito),
      destinazioni: destinazioni,
      hashEsistenti: await hashEsistenti(info.keys, esclusi: togli),
      utenteId: utente,
      nomeFile: nomeFile,
      formato: formato,
      contiPersonali: {
        for (final r in righe)
          if (r['tipo_spazio'] == 'personale') r['id'] as String,
      },
      regole: await regole(),
      contantiPerSpazio: await _contantiPerSpazio(),
      sottoconti: await sottoconti.elenco(),
      regoleSottoconti: await sottoconti.regole(),
    );
    final collegati = await scadenze.collegaImport(piano);
    final confermato = riconcilia == null ? piano : riconcilia.ritocca(piano);
    final daScrivere = ritocca == null ? confermato : ritocca(confermato);

    final saldi = <String, SaldoPartenza>{};
    for (final e in destinazioni.entries) {
      final conto = e.value.accountId;
      final restanti = (info[conto]!['movimenti'] as int) - (tolti[conto] ?? 0);
      if (restanti > 0 || saldi.containsKey(conto)) continue;
      final s = saldoIniziale(e.key);
      if (s != null) saldi[conto] = s;
    }

    await db.writeTransaction((tx) async {
      if (togli.isNotEmpty) await _cancellaMovimenti(tx.execute, togli);
      for (final e in saldi.entries) {
        await tx.execute(
          'UPDATE accounts SET saldo_iniziale_cent = ?, data_saldo_iniziale = ? WHERE id = ?',
          [e.value.saldoCent, e.value.dataTesto, e.key],
        );
      }
      await _scriviPiano(tx.execute, daScrivere);
      if (riconcilia != null) await riconcilia.scrivi(tx.execute, tx.getAll, _cancellaMovimenti);
      if (dopo != null) await dopo(tx.execute, tx.getAll, saldi.isNotEmpty);
    });
    return EsitoSalvataggio(
      // le gambe sul conto Contanti dei prelievi non sono movimenti dell'estratto
      importati: daScrivere.movimenti.where((m) {
        final h = m.valori['import_hash'];
        return h != null && !eInAttesa(h);
      }).length,
      inAttesa: daScrivere.movimenti.where((m) => eInAttesa(m.valori['import_hash'])).length,
      confermati: riconcilia?.confermati ?? 0,
      rientrati: riconcilia?.rientrati ?? 0,
      giaPresenti: piano.giaPresenti - (riconcilia?.giaSalvate ?? 0),
      senzaConto: piano.senzaConto,
      saldiImpostati: saldi.length,
      categorizzati: piano.categorizzatiDaRegole,
      collegatiScadenze: collegati,
    );
  }

}
