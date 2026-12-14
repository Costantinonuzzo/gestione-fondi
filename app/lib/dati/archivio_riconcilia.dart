part of 'archivio.dart';


/// `execute` di una transazione di scrittura.
typedef _Esegui = Future<Object?> Function(String sql, [List<Object?> parametri]);

/// Allinea i movimenti in attesa di un conto collegato a quello che dice la
/// banca, come fa Revolut: le voci nuove si salvano e contano subito nel saldo,
/// quelle contabilizzate diventano definitive (stesso movimento, con categorie,
/// etichette e scontrini gia' dati), quelle sparite senza essere contabilizzate
/// (pagamento non andato a buon fine) vengono tolte e i soldi rientrano.
class _RiconciliaAttese {
  _RiconciliaAttese._(this._esistenti, this._attese, this._correnti);

  /// Movimenti in attesa gia' salvati nel conto.
  final List<Map<String, Object?>> _esistenti;

  /// Movimenti in attesa appena letti dalla banca.
  final List<MovimentoProposto> _attese;

  /// Impronte delle voci che la banca mostra ancora in attesa.
  final Set<String> _correnti;

  /// Movimento in attesa -> valori del movimento contabilizzato che lo conferma.
  final _conferme = <String, Map<String, Object?>>{};
  int confermati = 0;
  int rientrati = 0;

  static Future<_RiconciliaAttese> leggi(
    PowerSyncDatabase db,
    String accountId,
    EsitoImportRevolut attese,
    EsitoImportRevolut contabilizzati,
  ) async {
    final esistenti = await db.getAll(
      "SELECT id, data, importo_cent, import_hash, COALESCE(descrizione, '') AS descrizione, giroconto_id "
      "FROM transactions WHERE account_id = ? AND deleted_at IS NULL AND import_hash LIKE '$prefissoInAttesa%'",
      [accountId],
    );
    // alcune banche mostrano per un po' la stessa voce sia in attesa sia contabilizzata: vale la seconda
    final contabili = {for (final m in contabilizzati.movimenti) m.importHash};
    final ancora = [
      for (final m in attese.movimenti)
        if (!contabili.contains(hashContabilizzato(m.importHash))) m,
    ];
    return _RiconciliaAttese._(
      [for (final r in esistenti) Map<String, Object?>.of(r)],
      ancora,
      {for (final m in ancora) m.importHash},
    );
  }

  /// Le voci in attesa gia' salvate e ancora in attesa: il piano le salta come doppioni.
  int get giaSalvate {
    final salvate = {for (final r in _esistenti) r['import_hash']};
    return _attese.where((m) => salvate.contains(m.importHash)).length;
  }

  /// I movimenti da pianificare: i contabilizzati e quelli in attesa.
  EsitoImportRevolut conAttese(EsitoImportRevolut esito) =>
      EsitoImportRevolut([...esito.movimenti, ..._attese], esito.scartate, esito.righeLette);

  List<Map<String, Object?>> get _spariti => [
    for (final r in _esistenti)
      if (!_correnti.contains(r['import_hash'])) r,
  ];

  /// Toglie dal piano i movimenti contabilizzati che confermano una voce in attesa.
  PianoImport ritocca(PianoImport piano) {
    final spariti = _spariti;
    if (spariti.isEmpty) return piano;
    final contabilizzati = [
      for (var i = 0; i < piano.movimenti.length; i++)
        if (piano.movimenti[i].valori['import_hash'] case final String h when !eInAttesa(h)) i,
    ];
    MovimentoInAttesaDaAbbinare voce(Map<String, Object?> v) => (
      hash: v['import_hash'] as String,
      data: DateTime.parse(v['data'] as String),
      importoCent: v['importo_cent'] as int,
      descrizione: (v['descrizione'] as String?) ?? '',
    );
    final abbinati = abbinaInAttesa(
      [for (final r in spariti) voce(r)],
      [for (final i in contabilizzati) voce(piano.movimenti[i].valori)],
    );
    if (abbinati.isEmpty) return piano;
    final togli = <String>{};
    final gambe = <String>{};
    for (final e in abbinati.entries) {
      final valori = piano.movimenti[contabilizzati[e.key]].valori;
      _conferme[spariti[e.value]['id'] as String] = valori;
      togli.add(valori['id'] as String);
      if (valori['giroconto_id'] case final String g) gambe.add(g);
    }
    final righe = [
      for (final m in piano.movimenti)
        if (!togli.contains(m.valori['id']) &&
            !(m.valori['import_hash'] == null && gambe.contains(m.valori['giroconto_id'])))
          m,
    ];
    final perBatch = <Object?, int>{};
    for (final m in righe) {
      final b = m.valori['import_batch_id'];
      if (b != null) perBatch[b] = (perBatch[b] ?? 0) + 1;
    }
    return PianoImport(
      [
        for (final b in piano.batch)
          if (perBatch[b['id']] case final n?) {...b, 'importati': n},
      ],
      righe,
      piano.giaPresenti,
      piano.senzaConto,
      categorizzatiDaRegole: piano.categorizzatiDaRegole,
    );
  }

  /// Scrive conferme, cambi d'importo delle voci ancora in attesa e voci rientrate.
  Future<void> scrivi(
    _Esegui esegui,
    _Leggi leggi,
    Future<void> Function(_Esegui esegui, Set<String> ids) cancella,
  ) async {
    Future<void> aggiorna(
      Map<String, Object?> r, {
      required String data,
      required int cent,
      String? hash,
    }) async {
      final id = r['id'] as String;
      await esegui(
        'UPDATE transactions SET data = ?, importo_cent = ?, importo_eur_cent = ?, import_hash = ? WHERE id = ?',
        [data, cent, cent, hash ?? r['import_hash'], id],
      );
      if (cent != r['importo_cent']) {
        // una sola riga di categoria segue l'importo; se il movimento e' diviso resta com'e'
        await esegui(
          'UPDATE transaction_splits SET importo_cent = ? WHERE transaction_id = ? AND deleted_at IS NULL '
          'AND (SELECT COUNT(*) FROM transaction_splits x WHERE x.transaction_id = ? AND x.deleted_at IS NULL) = 1',
          [cent, id, id],
        );
      }
      if (r['giroconto_id'] case final String g) {
        await esegui(
          'UPDATE transactions SET data = ?, importo_cent = ?, importo_eur_cent = ? '
          'WHERE giroconto_id = ? AND id <> ? AND import_hash IS NULL AND deleted_at IS NULL',
          [data, -cent, -cent, g, id],
        );
      }
    }

    final perHash = {for (final r in _esistenti) r['import_hash'] as String: r};
    for (final m in _attese) {
      final r = perHash[m.importHash];
      if (r == null) continue;
      final data = _giorno(m.data);
      if (r['importo_cent'] != m.importoCent || r['data'] != data) {
        await aggiorna(r, data: data, cent: m.importoCent);
      }
    }
    final via = <String>{};
    final gambe = <String>{};
    for (final r in _spariti) {
      final conferma = _conferme[r['id']];
      if (conferma != null) {
        await aggiorna(
          r,
          data: conferma['data'] as String,
          cent: conferma['importo_cent'] as int,
          hash: conferma['import_hash'] as String,
        );
        confermati++;
      } else {
        via.add(r['id'] as String);
        if (r['giroconto_id'] case final String g) gambe.add(g);
      }
    }
    if (via.isEmpty) return;
    rientrati = via.length;
    for (final g in gambe) {
      final altre = await leggi(
        'SELECT id FROM transactions WHERE giroconto_id = ? AND import_hash IS NULL AND deleted_at IS NULL',
        [g],
      );
      via.addAll([for (final a in altre) a['id'] as String]);
    }
    await cancella(esegui, via);
  }
}

/// `getAll` di una transazione.
typedef _Leggi = Future<List<Map<String, Object?>>> Function(String sql, [List<Object?> parametri]);

List<String> _elenco(Object? testo, String separatore) =>
    testo is String && testo.isNotEmpty ? testo.split(separatore) : <String>[];

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Elenchi lunghi divisi in pezzi, per non superare i parametri di una query.
Iterable<List<T>> _aPezzi<T>(List<T> elenco, [int dimensione = 400]) sync* {
  for (var i = 0; i < elenco.length; i += dimensione) {
    yield elenco.sublist(i, i + dimensione > elenco.length ? elenco.length : i + dimensione);
  }
}

String _giorno(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
