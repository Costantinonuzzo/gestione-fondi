import 'package:fondi_core/fondi_core.dart';
import 'package:powersync/powersync.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

class Spazio {
  Spazio(this.id, this.nome, this.tipo, this.ownerId);
  final String id;
  final String nome;
  final String tipo; // personale | condiviso
  final String? ownerId;
  bool get condiviso => tipo == 'condiviso';
}

class Conto {
  Conto({
    required this.id,
    required this.spaceId,
    required this.nome,
    required this.tipo,
    required this.saldoCent,
    required this.spazioCondiviso,
    this.istituto,
  });
  final String id;
  final String spaceId;
  final String nome;
  final String tipo;
  final String? istituto;
  final int saldoCent;
  final bool spazioCondiviso;
}

class VoceMovimento {
  VoceMovimento({
    required this.id,
    required this.data,
    required this.descrizione,
    required this.importoCent,
    required this.tipo,
    required this.conto,
    required this.categorie,
  });
  final String id;
  final DateTime data;
  final String descrizione;
  final int importoCent;
  final String tipo;
  final String conto;
  final String categorie;
}

/// Risultato del salvataggio di un import.
class EsitoSalvataggio {
  EsitoSalvataggio({
    required this.importati,
    required this.giaPresenti,
    required this.senzaConto,
    required this.saldiImpostati,
  });
  final int importati;
  final int giaPresenti;
  final int senzaConto;

  /// Conti nuovi il cui saldo di partenza e' stato preso dall'estratto.
  final int saldiImpostati;
}

class TotaliMese {
  TotaliMese(this.entrateCent, this.usciteCent);
  final int entrateCent;
  final int usciteCent;
  int get risparmioCent => entrateCent - usciteCent;
}

/// Letture e scritture sul database locale. Ogni scrittura finisce nella coda
/// di invio di PowerSync e da li' a Supabase e agli altri dispositivi.
class Archivio {
  Archivio(this.db, {required this.utenteId});

  final PowerSyncDatabase db;
  final String? Function() utenteId;

  String get _utente {
    final id = utenteId();
    if (id == null) throw StateError('Nessun utente collegato');
    return id;
  }

  // ---------------------------------------------------------------- letture

  Stream<List<Spazio>> spazi() => db
      .watch('SELECT id, nome, tipo, owner_id FROM spaces WHERE deleted_at IS NULL '
          "ORDER BY CASE tipo WHEN 'condiviso' THEN 0 ELSE 1 END, nome")
      .map((r) => [for (final x in r) Spazio(x['id'], x['nome'], x['tipo'], x['owner_id'])]);

  static const _sqlConti = '''
    SELECT a.id, a.space_id, a.nome, a.tipo, a.istituto, s.tipo AS tipo_spazio,
           COALESCE(a.saldo_iniziale_cent, 0) + COALESCE(SUM(
             CASE WHEN t.stato = 'registrato' AND t.deleted_at IS NULL
                   AND t.data >= COALESCE(a.data_saldo_iniziale, '0000-00-00')
                  THEN t.importo_cent ELSE 0 END), 0) AS saldo_cent
    FROM accounts a
    JOIN spaces s ON s.id = a.space_id
    LEFT JOIN transactions t ON t.account_id = a.id
    WHERE a.deleted_at IS NULL AND COALESCE(a.archiviato, 0) = 0
    GROUP BY a.id
    ORDER BY CASE s.tipo WHEN 'condiviso' THEN 0 ELSE 1 END, COALESCE(a.ordine, 0), a.nome
  ''';

  Stream<List<Conto>> conti() => db.watch(_sqlConti).map((r) => [
        for (final x in r)
          Conto(
            id: x['id'],
            spaceId: x['space_id'],
            nome: x['nome'],
            tipo: x['tipo'],
            istituto: x['istituto'],
            saldoCent: x['saldo_cent'] as int,
            spazioCondiviso: x['tipo_spazio'] == 'condiviso',
          )
      ]);

  Stream<List<VoceMovimento>> movimenti({int limite = 500}) => db.watch('''
        SELECT t.id, t.data, COALESCE(t.descrizione, '') AS descrizione, t.importo_cent, t.tipo,
               a.nome AS conto, COALESCE(group_concat(c.nome, ', '), '') AS categorie
        FROM transactions t
        JOIN accounts a ON a.id = t.account_id
        LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
        LEFT JOIN categories c ON c.id = s.category_id
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato'
        GROUP BY t.id
        ORDER BY t.data DESC, t.created_at DESC
        LIMIT ?
      ''', parameters: [limite]).map((r) => [
            for (final x in r)
              VoceMovimento(
                id: x['id'],
                data: DateTime.parse(x['data']),
                descrizione: x['descrizione'],
                importoCent: x['importo_cent'] as int,
                tipo: x['tipo'],
                conto: x['conto'],
                categorie: x['categorie'],
              )
          ]);

  /// Entrate e uscite del mese (giroconti esclusi, rimborsi sottratti dalle uscite).
  Stream<TotaliMese> totaliMese(DateTime mese) {
    final inizio = DateTime(mese.year, mese.month);
    final fine = DateTime(mese.year, mese.month + 1);
    return db.watch('''
      SELECT
        COALESCE(SUM(CASE WHEN t.tipo = 'entrata' THEN t.importo_cent ELSE 0 END), 0) AS entrate,
        COALESCE(SUM(CASE WHEN t.tipo IN ('uscita', 'rimborso') THEN -t.importo_cent ELSE 0 END), 0) AS uscite
      FROM transactions t
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data < ?
    ''', parameters: [_data(inizio), _data(fine)]).map(
        (r) => TotaliMese(r.first['entrate'] as int, r.first['uscite'] as int));
  }

  Future<Set<String>> hashEsistenti(Iterable<String> accountIds) async {
    final ids = accountIds.toList();
    if (ids.isEmpty) return {};
    final segnaposto = List.filled(ids.length, '?').join(', ');
    final r = await db.getAll(
        'SELECT import_hash FROM transactions WHERE import_hash IS NOT NULL '
        'AND deleted_at IS NULL AND account_id IN ($segnaposto)',
        ids);
    return {for (final x in r) x['import_hash'] as String};
  }

  // -------------------------------------------------------------- scritture

  /// Crea uno spazio condiviso; sul server il creatore diventa owner.
  Future<String> creaSpazioCondiviso(String nome) async {
    final id = _uuid.v4();
    await db.execute(
      "INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, ?, 'condiviso', ?)",
      [id, nome, _utente],
    );
    return id;
  }

  Future<String> creaConto({
    required String spaceId,
    required String nome,
    required String tipo,
    String? istituto,
    int saldoInizialeCent = 0,
    DateTime? dataSaldoIniziale,
  }) async {
    final id = _uuid.v4();
    await db.execute(
      'INSERT INTO accounts (id, space_id, nome, tipo, istituto, saldo_iniziale_cent, '
      'data_saldo_iniziale, created_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        spaceId,
        nome,
        tipo,
        istituto,
        saldoInizialeCent,
        _data(dataSaldoIniziale ?? DateTime.now()),
        _utente,
      ],
    );
    return id;
  }

  /// Salva un estratto Revolut nei conti scelti per ogni prodotto.
  /// I movimenti gia' importati vengono saltati. Per un conto ancora senza
  /// movimenti il saldo di partenza viene preso dall'estratto, cosi' il saldo
  /// nell'app coincide con quello della banca.
  Future<EsitoSalvataggio> importaRevolut({
    required EsitoImportRevolut esito,
    required Map<ProdottoRevolut, String> contoPerProdotto,
    required String nomeFile,
  }) async {
    final utente = _utente;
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

    final destinazioni = <ProdottoRevolut, DestinazioneConto>{
      for (final e in contoPerProdotto.entries)
        if (info[e.value] case final r?)
          e.key: DestinazioneConto(accountId: e.value, spaceId: r['space_id'] as String),
    };
    final piano = pianificaImport(
      esito: esito,
      destinazioni: destinazioni,
      hashEsistenti: await hashEsistenti(info.keys),
      utenteId: utente,
      nomeFile: nomeFile,
      contiPersonali: {
        for (final r in righe)
          if (r['tipo_spazio'] == 'personale') r['id'] as String,
      },
    );

    final saldi = <String, SaldoPartenza>{};
    for (final e in destinazioni.entries) {
      final conto = e.value.accountId;
      if ((info[conto]!['movimenti'] as int) > 0 || saldi.containsKey(conto)) continue;
      final s = saldoPartenza(esito, e.key);
      if (s != null) saldi[conto] = s;
    }

    await db.writeTransaction((tx) async {
      for (final e in saldi.entries) {
        await tx.execute(
          'UPDATE accounts SET saldo_iniziale_cent = ?, data_saldo_iniziale = ? WHERE id = ?',
          [e.value.saldoCent, e.value.dataTesto, e.key],
        );
      }
      await _scriviPiano(tx.execute, piano);
    });
    return EsitoSalvataggio(
      importati: piano.movimenti.length,
      giaPresenti: piano.giaPresenti,
      senzaConto: piano.senzaConto,
      saldiImpostati: saldi.length,
    );
  }

  /// Scrive un import in un'unica transazione locale (batch, movimenti, split).
  Future<void> salvaImport(PianoImport piano) =>
      db.writeTransaction((tx) => _scriviPiano(tx.execute, piano));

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

  Future<void> _inserisci(_Esegui esegui, String tabella, Map<String, Object?> valori) {
    final colonne = valori.keys.toList();
    final segnaposto = List.filled(colonne.length, '?').join(', ');
    return esegui(
      'INSERT INTO $tabella (${colonne.join(', ')}) VALUES ($segnaposto)',
      [for (final c in colonne) valori[c]],
    );
  }
}

/// `execute` di una transazione di scrittura.
typedef _Esegui = Future<Object?> Function(String sql, [List<Object?> parametri]);

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
