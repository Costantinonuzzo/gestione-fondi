part of 'archivio.dart';

/// Movimenti scritti a mano e modifiche di piu' movimenti insieme.
extension MovimentiArchivio on Archivio {
  // ------------------------------------------------------ movimenti a mano

  Future<({String spaceId, bool personale})> _infoConto(_Leggi leggi, String accountId) async {
    final r = await leggi(
      'SELECT a.space_id, s.tipo FROM accounts a JOIN spaces s ON s.id = a.space_id WHERE a.id = ?',
      [accountId],
    );
    if (r.isEmpty) throw StateError('Conto non trovato');
    return (spaceId: r.single['space_id'] as String, personale: r.single['tipo'] == 'personale');
  }

  /// Le categorie usate piu' spesso negli ultimi [giorni], per le pastiglie del
  /// nuovo movimento: prima le piu' usate, a parita' le piu' recenti. Senza
  /// "Da categorizzare" ed "Entrata varia", che non sono una scelta.
  Future<List<String>> categorieFrequenti({required bool entrata, int quante = 6, int giorni = 120}) async {
    final oggi = DateTime.now();
    final r = await db.getAll(
      '''
      SELECT s.category_id AS id, COUNT(*) AS n, MAX(t.data) AS ultima
      FROM transactions t
      JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      WHERE t.deleted_at IS NULL AND t.tipo <> 'giroconto' AND t.data >= ?
        AND ${entrata ? 't.importo_cent > 0' : 't.importo_cent < 0'} AND s.category_id IS NOT NULL
      GROUP BY s.category_id
      ORDER BY n DESC, ultima DESC
      LIMIT ?
    ''',
      [_data(DateTime(oggi.year, oggi.month, oggi.day - giorni)), quante + categorieDaSmistare.length],
    );
    return [
      for (final x in r)
        if (!categorieDaSmistare.contains(x['id'])) x['id'] as String,
    ].take(quante).toList();
  }

  /// Spesa o entrata inserita a mano. [importoCent] e' sempre positivo: il segno
  /// lo decide [entrata]. Senza [categoryId] resta da categorizzare.
  Future<String> creaMovimento({
    required String accountId,
    required bool entrata,
    required int importoCent,
    required DateTime data,
    required String descrizione,
    String? categoryId,
    String? note,
  }) {
    if (importoCent <= 0) throw ArgumentError('Importo non valido');
    final utente = _utente;
    return db.writeTransaction((tx) async {
      final conto = await _infoConto(tx.getAll, accountId);
      final id = _uuid.v4();
      final importo = entrata ? importoCent : -importoCent;
      await _inserisci(tx.execute, 'transactions', {
        'id': id,
        'space_id': conto.spaceId,
        'account_id': accountId,
        'tipo': entrata ? 'entrata' : 'uscita',
        'stato': 'registrato',
        'data': _data(data),
        'importo_cent': importo,
        'valuta': 'EUR',
        'importo_eur_cent': importo,
        'descrizione': descrizione,
        'note': note,
        'pagato_da': conto.personale ? utente : null,
        'created_by': utente,
      });
      await _inserisci(tx.execute, 'transaction_splits', {
        'id': _uuid.v4(),
        'space_id': conto.spaceId,
        'transaction_id': id,
        'category_id':
            categoryId ??
            idCategoria(entrata ? CategoriePredefinite.entrataVaria : CategoriePredefinite.daCategorizzare),
        'importo_cent': importo,
      });
      return id;
    });
  }

  static const _chiaveGuida = 'benvenuto';

  /// La guida al primo avvio e' gia' stata vista (o saltata) su questo dispositivo.
  Future<bool> guidaVista() async =>
      (await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiaveGuida])) != null;

  Future<void> segnaGuidaVista() => db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiaveGuida]);
    await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [_chiaveGuida, 'vista']);
  });

  /// Trasferimento tra due conti (anche di spazi diversi, es. dal personale al
  /// cointestato, o un prelievo verso i contanti): due gambe di giroconto.
  Future<String> creaTrasferimento({
    required String daContoId,
    required String aContoId,
    required int importoCent,
    required DateTime data,
    String? descrizione,
  }) {
    if (importoCent <= 0) throw ArgumentError('Importo non valido');
    if (daContoId == aContoId) throw ArgumentError('Scegli due conti diversi');
    final utente = _utente;
    return db.writeTransaction((tx) async {
      final giroconto = _uuid.v4();
      for (final (conto, importo) in [(daContoId, -importoCent), (aContoId, importoCent)]) {
        final info = await _infoConto(tx.getAll, conto);
        await _inserisci(tx.execute, 'transactions', {
          'id': _uuid.v4(),
          'space_id': info.spaceId,
          'account_id': conto,
          'tipo': 'giroconto',
          'stato': 'registrato',
          'data': _data(data),
          'importo_cent': importo,
          'valuta': 'EUR',
          'importo_eur_cent': importo,
          'descrizione': (descrizione == null || descrizione.trim().isEmpty) ? 'Trasferimento' : descrizione,
          'giroconto_id': giroconto,
          'pagato_da': info.personale ? utente : null,
          'created_by': utente,
        });
      }
      return giroconto;
    });
  }

  /// Un movimento che non e' ne' spesa ne' entrata e non ha un altro conto
  /// dall'altra parte: contanti prestati a qualcuno o tornati indietro.
  /// [importoCent] con segno: negativo esce dal conto, positivo entra.
  Future<String> creaGirocontoSemplice({
    required String accountId,
    required int importoCent,
    required DateTime data,
    required String descrizione,
    String? note,
  }) {
    if (importoCent == 0) throw ArgumentError('Importo non valido');
    final utente = _utente;
    return db.writeTransaction((tx) async {
      final info = await _infoConto(tx.getAll, accountId);
      final id = _uuid.v4();
      await _inserisci(tx.execute, 'transactions', {
        'id': id,
        'space_id': info.spaceId,
        'account_id': accountId,
        'tipo': 'giroconto',
        'stato': 'registrato',
        'data': _data(data),
        'importo_cent': importoCent,
        'valuta': 'EUR',
        'importo_eur_cent': importoCent,
        'descrizione': descrizione,
        'note': (note == null || note.trim().isEmpty) ? null : note.trim(),
        'pagato_da': info.personale ? utente : null,
        'created_by': utente,
      });
      return id;
    });
  }

  /// Mese in cui l'app ha cominciato ad avere movimenti, se e' iniziato a meta'
  /// (banca collegata o estratto importato da quel giorno): racconta solo un
  /// pezzo di mese e nelle medie e nei confronti non conta. Chiave "YYYY-MM",
  /// null se il primo mese e' intero (movimenti dal giorno 1, 2 o 3).
  Future<String?> meseParziale() async {
    final r = await db.get(
      "SELECT MIN(data) AS primo FROM transactions WHERE deleted_at IS NULL AND stato = 'registrato'",
    );
    final primo = DateTime.tryParse('${r['primo'] ?? ''}');
    return primo != null && primo.day > 3 ? _data(primo).substring(0, 7) : null;
  }

  /// Nuovo valore di un bene, un investimento o un prestito: un giroconto
  /// senza controparte con la differenza dal saldo di quel giorno, cosi' non
  /// conta ne' come spesa ne' come entrata. Null se il valore e' gia' quello.
  ///
  /// Per un conto deposito ([interessi]) la differenza in piu' e' un'entrata
  /// "Interessi"; quella in meno, o con [descrizione], resta una correzione.
  Future<String?> aggiornaValore(
    String accountId, {
    required int valoreCent,
    required DateTime data,
    String? descrizione,
    bool interessi = false,
  }) {
    final utente = _utente;
    return db.writeTransaction((tx) async {
      final r = await tx.get(
        """
        SELECT a.data_saldo_iniziale, COALESCE(a.saldo_iniziale_cent, 0) + COALESCE((
          SELECT SUM(t.importo_cent) FROM transactions t
          WHERE t.account_id = a.id AND t.stato = 'registrato' AND t.deleted_at IS NULL
            AND t.data >= COALESCE(a.data_saldo_iniziale, '0000-00-00') AND t.data <= ?), 0) AS saldo
        FROM accounts a WHERE a.id = ?
        """,
        [_data(data), accountId],
      );
      final partenza = DateTime.tryParse('${r['data_saldo_iniziale'] ?? ''}');
      if (partenza != null && data.isBefore(DateTime(partenza.year, partenza.month, partenza.day))) {
        throw ArgumentError('La data è prima del saldo di partenza del conto: cambia il saldo di partenza.');
      }
      final differenza = valoreCent - (r['saldo'] as int);
      if (differenza == 0) return null;
      final info = await _infoConto(tx.getAll, accountId);
      final comeInteressi = interessi && differenza > 0;
      final testo = comeInteressi ? 'Interessi' : (descrizione ?? descrizioneAggiornamentoValore);
      if (!comeInteressi) {
        // due correzioni nello stesso giorno (es. allineamento alla banca prima e dopo
        // aver registrato il movimento che mancava) diventano una sola; se si
        // annullano a vicenda non resta niente
        final stessa = await tx.getOptional(
          "SELECT id, importo_cent FROM transactions WHERE account_id = ? AND data = ? AND tipo = 'giroconto' "
          "AND stato = 'registrato' AND descrizione = ? AND giroconto_id IS NULL AND deleted_at IS NULL",
          [accountId, _data(data), testo],
        );
        if (stessa != null) {
          final id = stessa['id'] as String;
          final somma = (stessa['importo_cent'] as int) + differenza;
          if (somma == 0) {
            await _cancellaMovimenti(tx.execute, {id});
          } else {
            await tx.execute('UPDATE transactions SET importo_cent = ?, importo_eur_cent = ? WHERE id = ?', [
              somma,
              somma,
              id,
            ]);
          }
          return id;
        }
      }
      final id = _uuid.v4();
      await _inserisci(tx.execute, 'transactions', {
        'id': id,
        'space_id': info.spaceId,
        'account_id': accountId,
        'tipo': comeInteressi ? 'entrata' : 'giroconto',
        'stato': 'registrato',
        'data': _data(data),
        'importo_cent': differenza,
        'valuta': 'EUR',
        'importo_eur_cent': differenza,
        'descrizione': testo,
        'pagato_da': info.personale ? utente : null,
        'created_by': utente,
      });
      if (comeInteressi) {
        await _inserisci(tx.execute, 'transaction_splits', {
          'id': _uuid.v4(),
          'space_id': info.spaceId,
          'transaction_id': id,
          'category_id': idCategoria('entrata.patrimonio.rendimenti.interessi_sul_conto'),
          'importo_cent': differenza,
        });
      }
      return id;
    });
  }

  /// Corregge un movimento inserito a mano. Un trasferimento corregge anche l'altra gamba.
  Future<void> modificaMovimento(
    VoceMovimento m, {
    required int importoCent,
    required DateTime data,
    required String descrizione,
    String? note,
  }) {
    if (!m.manuale) throw StateError('Si possono modificare solo i movimenti inseriti a mano');
    if (importoCent <= 0) throw ArgumentError('Importo non valido');
    final importo = m.importoCent < 0 ? -importoCent : importoCent;
    return db.writeTransaction((tx) async {
      await tx.execute(
        'UPDATE transactions SET importo_cent = ?, importo_eur_cent = ?, data = ?, descrizione = ?, note = ? '
        'WHERE id = ?',
        [importo, importo, _data(data), descrizione, note, m.id],
      );
      final righe = await tx.getAll(
        'SELECT id, category_id FROM transaction_splits WHERE transaction_id = ? AND deleted_at IS NULL',
        [m.id],
      );
      if (righe.length == 1) {
        await tx.execute('UPDATE transaction_splits SET importo_cent = ? WHERE id = ?', [
          importo,
          righe.single['id'],
        ]);
      } else if (righe.length > 1) {
        // una divisione su piu' categorie non torna piu' col totale: resta la prima
        await tx.execute(
          'UPDATE transaction_splits SET deleted_at = ? WHERE transaction_id = ? AND deleted_at IS NULL',
          [DateTime.now().toUtc().toIso8601String(), m.id],
        );
        await _assegna(tx.execute, tx.getAll, m.id, m.spaceId, importo, righe.first['category_id'] as String);
      }
      if (m.girocontoId != null) {
        await tx.execute(
          'UPDATE transactions SET importo_cent = ?, importo_eur_cent = ?, data = ?, descrizione = ? '
          'WHERE giroconto_id = ? AND id <> ? AND deleted_at IS NULL',
          [-importo, -importo, _data(data), descrizione, m.girocontoId, m.id],
        );
      }
    });
  }

  /// Elimina un movimento inserito a mano (con l'altra gamba, se e' un trasferimento a mano).
  Future<void> eliminaMovimento(VoceMovimento m) async {
    if (!m.manuale) throw StateError('Si possono eliminare solo i movimenti inseriti a mano');
    final ids = {m.id};
    if (m.girocontoId != null) {
      final altre = await db.getAll(
        'SELECT id FROM transactions WHERE giroconto_id = ? AND deleted_at IS NULL AND '
        'import_hash IS NULL AND import_batch_id IS NULL',
        [m.girocontoId],
      );
      ids.addAll([for (final r in altre) r['id'] as String]);
    }
    await db.writeTransaction((tx) => _cancellaMovimenti(tx.execute, ids));
  }

  /// Divide un movimento su piu' categorie. Gli importi hanno lo stesso segno del
  /// movimento e la loro somma deve essere uguale all'importo.
  Future<void> dividiMovimento(VoceMovimento m, List<({String categoryId, int importoCent})> righe) {
    if (m.giroconto) throw StateError('I trasferimenti non hanno categoria');
    if (righe.isEmpty) throw ArgumentError('Serve almeno una riga');
    final somma = righe.fold<int>(0, (t, r) => t + r.importoCent);
    if (somma != m.importoCent) throw ArgumentError('La somma delle righe non è uguale all\'importo');
    if (righe.any((r) => r.importoCent == 0 || r.importoCent.sign != m.importoCent.sign)) {
      throw ArgumentError('Ogni riga deve avere un importo dello stesso segno del movimento');
    }
    return db.writeTransaction((tx) async {
      await tx.execute(
        'UPDATE transaction_splits SET deleted_at = ? WHERE transaction_id = ? AND deleted_at IS NULL',
        [DateTime.now().toUtc().toIso8601String(), m.id],
      );
      for (final r in righe) {
        await _inserisci(tx.execute, 'transaction_splits', {
          'id': _uuid.v4(),
          'space_id': m.spaceId,
          'transaction_id': m.id,
          'category_id': r.categoryId,
          'importo_cent': r.importoCent,
        });
      }
    });
  }

  /// Righe di categoria di un movimento.
  Future<List<({String categoryId, int importoCent})>> righeDi(String transactionId) async {
    final r = await db.getAll(
      'SELECT category_id, importo_cent FROM transaction_splits '
      'WHERE transaction_id = ? AND deleted_at IS NULL ORDER BY ABS(importo_cent) DESC, id',
      [transactionId],
    );
    return [
      for (final x in r) (categoryId: x['category_id'] as String, importoCent: x['importo_cent'] as int),
    ];
  }

  // ---------------------------------------------------- piu' movimenti insieme

  /// Stessa categoria a piu' movimenti; salta trasferimenti e movimenti divisi.
  /// Restituisce quanti ne ha cambiati.
  Future<int> assegnaCategoriaATutti(Iterable<VoceMovimento> movimenti, String categoryId) =>
      db.writeTransaction((tx) async {
        var n = 0;
        for (final m in movimenti) {
          if (m.giroconto || m.numeroSplit > 1) continue;
          await _assegna(tx.execute, tx.getAll, m.id, m.spaceId, m.importoCent, categoryId);
          n++;
        }
        return n;
      });

  /// Segna (o toglie) come trasferimento interno piu' movimenti. Restituisce quanti ne ha cambiati.
  Future<int> segnaTrasferimentoATutti(
    Iterable<VoceMovimento> movimenti, {
    required bool trasferimento,
  }) async {
    var n = 0;
    for (final m in movimenti) {
      if (m.tipo == 'rimborso' || m.giroconto == trasferimento) continue;
      await segnaTrasferimento(m, trasferimento: trasferimento);
      n++;
    }
    return n;
  }

}
