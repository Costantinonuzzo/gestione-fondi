part of 'archivio.dart';

/// Conti: creazione, modifica, ordine, archivio ed eliminazione.
extension ContiArchivio on Archivio {
  // ------------------------------------------------------------------ conti

  /// Conti archiviati (non contano nei totali), per riprenderli.
  Stream<List<Conto>> contiArchiviati() => db
      .watch(
        'SELECT a.id, a.space_id, a.nome, a.tipo, a.istituto, s.tipo AS tipo_spazio '
        'FROM accounts a JOIN spaces s ON s.id = a.space_id '
        'WHERE a.deleted_at IS NULL AND COALESCE(a.archiviato, 0) = 1 ORDER BY a.nome',
      )
      .map(
        (r) => [
          for (final x in r)
            Conto(
              id: x['id'],
              spaceId: x['space_id'],
              nome: x['nome'],
              tipo: x['tipo'],
              istituto: x['istituto'],
              saldoCent: 0,
              spazioCondiviso: x['tipo_spazio'] == 'condiviso',
            ),
        ],
      );

  /// Dati modificabili di un conto.
  Future<DatiConto> datiConto(String id) async {
    final r = await db.get(
      'SELECT nome, tipo, istituto, COALESCE(saldo_iniziale_cent, 0) AS saldo, data_saldo_iniziale, '
      'COALESCE(archiviato, 0) AS archiviato, conto_padre_id, '
      '(SELECT COUNT(*) FROM transactions t WHERE t.account_id = accounts.id AND t.deleted_at IS NULL) '
      'AS movimenti FROM accounts WHERE id = ?',
      [id],
    );
    return DatiConto(
      nome: r['nome'] as String,
      tipo: r['tipo'] as String,
      istituto: r['istituto'] as String?,
      saldoInizialeCent: r['saldo'] as int,
      dataSaldoIniziale: DateTime.tryParse('${r['data_saldo_iniziale']}') ?? DateTime.now(),
      archiviato: r['archiviato'] == 1,
      movimenti: r['movimenti'] as int,
      contoPadreId: r['conto_padre_id'] as String?,
    );
  }

  Future<void> modificaConto(
    String id, {
    required String nome,
    required String tipo,
    String? istituto,
    required int saldoInizialeCent,
    required DateTime dataSaldoIniziale,
    String? contoPadreId,
  }) => db.execute(
    'UPDATE accounts SET nome = ?, tipo = ?, istituto = ?, saldo_iniziale_cent = ?, data_saldo_iniziale = ?, '
    'conto_padre_id = ? WHERE id = ?',
    [nome, tipo, istituto, saldoInizialeCent, _data(dataSaldoIniziale), _padre(id, contoPadreId), id],
  );

  /// Un conto non puo' essere il conto principale di se stesso.
  static String? _padre(String id, String? contoPadreId) => contoPadreId == id ? null : contoPadreId;

  Future<void> archiviaConto(String id, {required bool archiviato}) =>
      db.execute('UPDATE accounts SET archiviato = ? WHERE id = ?', [archiviato ? 1 : 0, id]);

  /// Elimina un conto senza movimenti (quelli con movimenti si archiviano).
  Future<void> eliminaConto(String id) => db.writeTransaction((tx) async {
    final n = await tx.getAll(
      'SELECT COUNT(*) AS n FROM transactions WHERE account_id = ? AND deleted_at IS NULL',
      [id],
    );
    if ((n.single['n'] as int) > 0) {
      throw StateError('Il conto ha dei movimenti: archivialo per toglierlo dai totali');
    }
    await tx.execute('UPDATE accounts SET deleted_at = ? WHERE id = ?', [
      DateTime.now().toUtc().toIso8601String(),
      id,
    ]);
  });

  /// Sposta un conto di un posto in su ([su]) o in giu' tra i conti del suo spazio.
  Future<void> spostaConto(String id, {required bool su}) => db.writeTransaction((tx) async {
    final spazio = (await tx.getAll('SELECT space_id FROM accounts WHERE id = ?', [id])).single['space_id'];
    final conti = [
      for (final r in await tx.getAll(
        'SELECT id FROM accounts WHERE space_id = ? AND deleted_at IS NULL AND COALESCE(archiviato, 0) = 0 '
        'ORDER BY COALESCE(ordine, 0), nome',
        [spazio],
      ))
        r['id'] as String,
    ];
    final i = conti.indexOf(id);
    final j = su ? i - 1 : i + 1;
    if (i < 0 || j < 0 || j >= conti.length) return;
    conti[i] = conti[j];
    conti[j] = id;
    for (final (k, conto) in conti.indexed) {
      await tx.execute('UPDATE accounts SET ordine = ? WHERE id = ? AND COALESCE(ordine, -1) <> ?', [
        k,
        conto,
        k,
      ]);
    }
  });

  /// Il conto Contanti (il primo, se sono piu') di ogni spazio, per i prelievi al bancomat.
  Future<Map<String, String>> _contantiPerSpazio() async {
    final r = await db.getAll(
      "SELECT id, space_id FROM accounts WHERE tipo = 'contanti' AND deleted_at IS NULL "
      'AND COALESCE(archiviato, 0) = 0 ORDER BY COALESCE(ordine, 0), created_at DESC',
    );
    final mappa = <String, String>{};
    for (final x in r) {
      mappa.putIfAbsent(x['space_id'] as String, () => x['id'] as String);
    }
    return mappa;
  }

  /// Segna un movimento come trasferimento interno (giroconto: denaro spostato tra
  /// conti propri o in contanti), senza categoria e fuori dai totali di spese ed
  /// entrate. Con [trasferimento] false torna uscita o entrata secondo il segno,
  /// da categorizzare.
  Future<void> segnaTrasferimento(VoceMovimento m, {required bool trasferimento}) async {
    final scollega = trasferimento ? null : await sottoconti.scollegamento(m);
    return db.writeTransaction((tx) async {
      final adesso = DateTime.now().toUtc().toIso8601String();
      await tx.execute(
        'UPDATE transaction_splits SET deleted_at = ? WHERE transaction_id = ? AND deleted_at IS NULL',
        [adesso, m.id],
      );
      if (trasferimento) {
        await tx.execute("UPDATE transactions SET tipo = 'giroconto' WHERE id = ?", [m.id]);
        return;
      }
      // un trasferimento col conto deposito: sparisce anche la sua gamba nel deposito
      await scollega?.call(tx.execute);
      final entrata = m.importoCent > 0;
      await tx.execute('UPDATE transactions SET tipo = ?, giroconto_id = NULL WHERE id = ?', [
        entrata ? 'entrata' : 'uscita',
        m.id,
      ]);
      await tx.execute(
        'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) VALUES (?, ?, ?, ?, ?)',
        [
          _uuid.v4(),
          m.spaceId,
          m.id,
          idCategoria(entrata ? CategoriePredefinite.entrataVaria : CategoriePredefinite.daCategorizzare),
          m.importoCent,
        ],
      );
    });
  }

  /// Assegna una categoria a un movimento con una sola riga di categoria
  /// (o senza: in quel caso la crea).
  Future<void> assegnaCategoria(VoceMovimento m, String categoryId) async {
    await db.writeTransaction(
      (tx) => _assegna(tx.execute, tx.getAll, m.id, m.spaceId, m.importoCent, categoryId),
    );
  }

  Future<void> _assegna(
    _Esegui esegui,
    _Leggi leggi,
    String transactionId,
    String spaceId,
    int importoCent,
    String categoryId,
  ) async {
    final split = await leggi(
      'SELECT id FROM transaction_splits WHERE transaction_id = ? AND deleted_at IS NULL',
      [transactionId],
    );
    if (split.length > 1) {
      throw StateError('Il movimento è diviso su più categorie: modifica le singole righe.');
    }
    if (split.isEmpty) {
      await esegui(
        'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) VALUES (?, ?, ?, ?, ?)',
        [_uuid.v4(), spaceId, transactionId, categoryId, importoCent],
      );
    } else {
      await esegui('UPDATE transaction_splits SET category_id = ? WHERE id = ? AND category_id IS NOT ?', [
        categoryId,
        split.single['id'],
        categoryId,
      ]);
    }
  }

  /// Salva una regola e la applica ai movimenti ancora da categorizzare.
  Future<EsitoRegola> creaRegolaEApplica({
    required String spaceId,
    required String testo,
    required String categoryId,
    required String tipoCategoria,
    String? nome,
  }) async {
    final regola = Regola(
      id: _uuid.v4(),
      spaceId: spaceId,
      nome: nome ?? testo.trim(),
      testi: [testo],
      verso: VersoRegola.perTipoCategoria(tipoCategoria),
      categoryId: categoryId,
    );
    if (regola.testi.isEmpty) throw ArgumentError('Testo della regola vuoto');
    final ids = await simili(regola);
    await db.writeTransaction((tx) async {
      await _inserisci(tx.execute, 'rules', regola.comeRiga());
      for (final id in ids) {
        await tx.execute(
          'UPDATE transaction_splits SET category_id = ? WHERE transaction_id = ? AND deleted_at IS NULL',
          [categoryId, id],
        );
      }
    });
    return EsitoRegola(regola, ids.length);
  }

  /// Scrive un import in un'unica transazione locale (batch, movimenti, split).
  Future<void> salvaImport(PianoImport piano) => db.writeTransaction((tx) => _scriviPiano(tx.execute, piano));

  Future<void> _scriviPiano(_Esegui esegui, PianoImport piano) async {
    for (final b in piano.batch) {
      await _inserisci(esegui, 'import_batches', b);
    }
    for (final m in piano.movimenti) {
      await _inserisci(esegui, 'transactions', m.valori);
      for (final s in m.split) {
        await _inserisci(esegui, 'transaction_splits', s);
      }
    }
  }

  /// Cancella (in modo logico) dei movimenti con le loro righe di categoria.
  Future<void> _cancellaMovimenti(_Esegui esegui, Set<String> ids) async {
    final adesso = DateTime.now().toUtc().toIso8601String();
    for (final pezzo in _aPezzi(ids.toList())) {
      final segnaposto = List.filled(pezzo.length, '?').join(', ');
      await esegui(
        'UPDATE transactions SET deleted_at = ? WHERE deleted_at IS NULL AND id IN ($segnaposto)',
        [adesso, ...pezzo],
      );
      await esegui(
        'UPDATE transaction_splits SET deleted_at = ? WHERE deleted_at IS NULL AND transaction_id IN ($segnaposto)',
        [adesso, ...pezzo],
      );
    }
  }

  Future<void> _inserisci(_Esegui esegui, String tabella, Map<String, Object?> valori) {
    final colonne = valori.keys.toList();
    final segnaposto = List.filled(colonne.length, '?').join(', ');
    return esegui('INSERT INTO $tabella (${colonne.join(', ')}) VALUES ($segnaposto)', [
      for (final c in colonne) valori[c],
    ]);
  }
}
