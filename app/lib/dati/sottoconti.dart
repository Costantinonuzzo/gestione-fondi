import 'package:fondi_core/fondi_core.dart';
import 'package:powersync/powersync.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';

const _uuid = Uuid();

/// Esegue un'istruzione SQL dentro una transazione di scrittura (es. tx.execute).
typedef Esegui = Future<Object?> Function(String sql, [List<Object?> parametri]);

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Conti che la banca non fa leggere (il conto deposito Revolut, un
/// salvadanaio) legati al conto principale da cui si riempiono: i
/// trasferimenti letti dal conto principale creano l'altra gamba nel
/// sottoconto, cosi' il suo saldo resta giusto senza estratti.
class ArchivioSottoconti {
  ArchivioSottoconti(this.archivio);

  final Archivio archivio;
  PowerSyncDatabase get db => archivio.db;

  /// Tipi di conto che possono avere un conto principale.
  static const tipi = {'risparmio', 'salvadanaio'};

  /// Tipi di conto che possono fare da conto principale.
  static const tipiPrincipali = {'corrente', 'carta_prepagata'};

  /// Sottoconti da riempire dal conto principale: senza movimenti propri da
  /// un estratto o dalla banca (quelli arrivano gia' con la loro gamba).
  Future<List<Sottoconto>> elenco({String? contoPadreId}) async {
    final righe = await db.getAll(
      '''
      SELECT a.id, a.space_id, a.conto_padre_id, a.tipo, a.nome, a.data_saldo_iniziale, s.tipo AS tipo_spazio
      FROM accounts a
      JOIN spaces s ON s.id = a.space_id
      JOIN accounts p ON p.id = a.conto_padre_id AND p.deleted_at IS NULL
      WHERE a.deleted_at IS NULL AND COALESCE(a.archiviato, 0) = 0
        AND (? IS NULL OR a.conto_padre_id = ?)
        AND NOT EXISTS (
          SELECT 1 FROM transactions t
          WHERE t.account_id = a.id AND t.deleted_at IS NULL AND t.import_hash IS NOT NULL)
      ORDER BY a.nome
      ''',
      [contoPadreId, contoPadreId],
    );
    return [
      for (final x in righe)
        Sottoconto(
          accountId: x['id'] as String,
          spaceId: x['space_id'] as String,
          contoPadreId: x['conto_padre_id'] as String,
          tipo: x['tipo'] as String? ?? '',
          nome: x['nome'] as String? ?? '',
          dal: DateTime.tryParse('${x['data_saldo_iniziale'] ?? ''}'),
          personale: x['tipo_spazio'] == 'personale',
        ),
    ];
  }

  /// Regole "questo testo e' un trasferimento col sottoconto".
  Future<List<RegolaSottoconto>> regole() async {
    final righe = await db.getAll(
      "SELECT * FROM rules WHERE deleted_at IS NULL AND COALESCE(attiva, 1) = 1 AND azioni LIKE '%giroconto_con%'",
    );
    return [for (final x in righe) ?RegolaSottoconto.daRiga(x)];
  }

  /// Collega i trasferimenti gia' arrivati nei conti principali, dal giorno
  /// del saldo di partenza di ogni sottoconto. Restituisce quanti.
  Future<int> collegaPassati() async {
    final sottoconti = await elenco();
    if (sottoconti.isEmpty) return 0;
    final regole = await this.regole();
    final padri = {for (final s in sottoconti) s.contoPadreId}.toList();
    final utente = archivio.utenteId();
    return db.writeTransaction((tx) async {
      final righe = await tx.getAll('''
        SELECT * FROM transactions
        WHERE deleted_at IS NULL AND stato = 'registrato' AND giroconto_id IS NULL
          AND account_id IN (${List.filled(padri.length, '?').join(', ')})
        ORDER BY data
        ''', padri);
      var n = 0;
      for (final x in righe) {
        final data = DateTime.tryParse('${x['data'] ?? ''}');
        if (data == null) continue;
        final s = sottocontoDelMovimento(
          accountId: x['account_id'] as String,
          data: data,
          descrizione: x['descrizione'] as String? ?? '',
          note: x['note'] as String?,
          sottoconti: sottoconti,
          regole: regole,
        );
        if (s == null) continue;
        await _collega(tx.execute, x, s, utente);
        n++;
      }
      return n;
    });
  }

  /// [m] e' un trasferimento col sottoconto [s]: crea l'altra gamba e ricorda
  /// il testo per i prossimi movimenti (e per quelli gia' arrivati).
  /// Restituisce quanti altri movimenti sono stati collegati con lo stesso testo.
  Future<int> segnaTrasferimento(VoceMovimento m, Sottoconto s) async {
    final utente = archivio.utenteId();
    final testo = normalizzaTesto(m.descrizione);
    await db.writeTransaction((tx) async {
      final x = await tx.get('SELECT * FROM transactions WHERE id = ?', [m.id]);
      if (x['giroconto_id'] != null) {
        throw StateError('Il movimento e\' gia\' un trasferimento tra due conti');
      }
      await _collega(tx.execute, x, s, utente);
      // un testo troppo corto riconoscerebbe movimenti che non c'entrano
      if (testo.length < 4) return;
      final regola = RegolaSottoconto(
        id: _uuid.v4(),
        spaceId: s.spaceId,
        contoPadreId: s.contoPadreId,
        sottocontoId: s.accountId,
        testi: [m.descrizione],
        nome: 'Trasferimenti con ${s.nome}',
      );
      final riga = regola.comeRiga();
      await tx.execute(
        'INSERT INTO rules (${riga.keys.join(', ')}) VALUES (${List.filled(riga.length, '?').join(', ')})',
        riga.values.toList(),
      );
    });
    return testo.length < 4 ? 0 : collegaPassati();
  }

  /// Come togliere il collegamento di [m] col sottoconto (se c'e'): cancella
  /// l'altra gamba creata dall'app e le regole che riconoscerebbero di nuovo il
  /// movimento. Si legge prima e si scrive con [Esegui] dentro la transazione
  /// che rende [m] di nuovo spesa o entrata.
  Future<Future<void> Function(Esegui esegui)> scollegamento(VoceMovimento m) async {
    if (m.girocontoId == null) return (_) async {};
    final figli = [for (final f in await elenco(contoPadreId: m.accountId)) f.accountId];
    if (figli.isEmpty) return (_) async {};
    final testo = [m.descrizione, m.note].whereType<String>().join(' ');
    final regole = [
      for (final r in await this.regole())
        if (r.corrisponde(accountId: m.accountId, testo: testo)) r.id,
    ];
    return (esegui) async {
      final ora = DateTime.now().toUtc().toIso8601String();
      await esegui(
        '''
        UPDATE transactions SET deleted_at = ?
        WHERE giroconto_id = ? AND id <> ? AND deleted_at IS NULL AND import_hash IS NULL
          AND account_id IN (${List.filled(figli.length, '?').join(', ')})
        ''',
        [ora, m.girocontoId, m.id, ...figli],
      );
      for (final id in regole) {
        await esegui('UPDATE rules SET deleted_at = ? WHERE id = ?', [ora, id]);
      }
    };
  }

  /// Il sottoconto dall'altra parte di un trasferimento, se c'e'.
  Future<String?> nomeAltraGamba(VoceMovimento m) async {
    if (m.girocontoId == null) return null;
    final r = await db.getOptional(
      '''
      SELECT a.nome FROM transactions t JOIN accounts a ON a.id = t.account_id
      WHERE t.giroconto_id = ? AND t.id <> ? AND t.deleted_at IS NULL AND a.conto_padre_id = ?
      ''',
      [m.girocontoId, m.id, m.accountId],
    );
    return r?['nome'] as String?;
  }

  Future<void> _collega(Esegui esegui, Map<String, Object?> x, Sottoconto s, String? utente) async {
    final giroconto = _uuid.v4();
    final importo = x['importo_cent'] as int;
    final importoEur = x['importo_eur_cent'] as int? ?? importo;
    await esegui("UPDATE transactions SET tipo = 'giroconto', giroconto_id = ? WHERE id = ?", [
      giroconto,
      x['id'],
    ]);
    await esegui(
      'UPDATE transaction_splits SET deleted_at = ? WHERE transaction_id = ? AND deleted_at IS NULL',
      [DateTime.now().toUtc().toIso8601String(), x['id']],
    );
    await esegui(
      'INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, valuta, '
      'importo_eur_cent, descrizione, note, giroconto_id, pagato_da, created_by) '
      "VALUES (?, ?, ?, 'giroconto', 'registrato', ?, ?, ?, ?, ?, ?, ?, ?, ?)",
      [
        _uuid.v4(),
        s.spaceId,
        s.accountId,
        x['data'] ?? _data(DateTime.now()),
        -importo,
        x['valuta'] ?? 'EUR',
        -importoEur,
        x['descrizione'],
        x['note'],
        giroconto,
        s.personale ? utente : null,
        utente,
      ],
    );
  }
}
