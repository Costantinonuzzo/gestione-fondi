import 'package:powersync/powersync.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// Etichetta libera di uno spazio (es. "Vacanza in Sicilia", "Regali di Natale"):
/// raggruppa movimenti di categorie diverse.
class Etichetta {
  const Etichetta(this.id, this.spaceId, this.nome);
  final String id;
  final String spaceId;
  final String nome;

  static Etichetta daRiga(Map<String, Object?> r) =>
      Etichetta(r['id'] as String, r['space_id'] as String, r['nome'] as String);
}

/// "  vacanza   sicilia " -> "vacanza sicilia".
String nomeEtichetta(String nome) => nome.trim().replaceAll(RegExp(r'\s+'), ' ');

class ArchivioEtichette {
  ArchivioEtichette(this.db);
  final PowerSyncDatabase db;

  /// Etichette di uno spazio (o di tutti), in ordine alfabetico.
  Stream<List<Etichetta>> elenco({String? spaceId}) => db
      .watch(
        'SELECT id, space_id, nome FROM tags WHERE deleted_at IS NULL AND (?1 IS NULL OR space_id = ?1) '
        'ORDER BY nome COLLATE NOCASE',
        parameters: [spaceId],
      )
      .map((r) => [for (final x in r) Etichetta.daRiga(x)]);

  /// Etichette di un movimento.
  Stream<List<Etichetta>> diMovimento(String transactionId) => db
      .watch(
        '''
        SELECT g.id, g.space_id, g.nome FROM transaction_tags tt JOIN tags g ON g.id = tt.tag_id
        WHERE tt.transaction_id = ? AND g.deleted_at IS NULL
        ORDER BY g.nome COLLATE NOCASE
      ''',
        parameters: [transactionId],
      )
      .map((r) => [for (final x in r) Etichetta.daRiga(x)]);

  /// L'etichetta dello spazio con questo nome (maiuscole a parte); se non c'e' la crea.
  Future<Etichetta> trovaOCrea(String spaceId, String nome) async {
    final pulito = nomeEtichetta(nome);
    if (pulito.isEmpty) throw ArgumentError('Nome dell\'etichetta vuoto');
    final r = await db.getOptional(
      'SELECT id, space_id, nome FROM tags WHERE space_id = ? AND deleted_at IS NULL AND lower(nome) = lower(?)',
      [spaceId, pulito],
    );
    if (r != null) return Etichetta.daRiga(r);
    final id = _uuid.v4();
    await db.execute('INSERT INTO tags (id, space_id, nome) VALUES (?, ?, ?)', [id, spaceId, pulito]);
    return Etichetta(id, spaceId, pulito);
  }

  /// Mette l'etichetta al movimento (dello stesso spazio), se non c'e' gia'.
  Future<void> aggiungi({required String transactionId, required Etichetta etichetta}) =>
      db.writeTransaction((tx) async {
        final c = await tx.getOptional(
          'SELECT id FROM transaction_tags WHERE transaction_id = ? AND tag_id = ?',
          [transactionId, etichetta.id],
        );
        if (c != null) return;
        await tx.execute(
          'INSERT INTO transaction_tags (id, space_id, transaction_id, tag_id) VALUES (?, ?, ?, ?)',
          [_uuid.v4(), etichetta.spaceId, transactionId, etichetta.id],
        );
      });

  Future<void> togli({required String transactionId, required String tagId}) => db.execute(
    'DELETE FROM transaction_tags WHERE transaction_id = ? AND tag_id = ?',
    [transactionId, tagId],
  );

  /// Rinomina; se nello spazio c'e' gia' un'etichetta con quel nome, le unisce.
  Future<void> rinomina(Etichetta e, String nome) async {
    final pulito = nomeEtichetta(nome);
    if (pulito.isEmpty || pulito == e.nome) return;
    final altra = await db.getOptional(
      'SELECT id FROM tags WHERE space_id = ? AND id <> ? AND deleted_at IS NULL AND lower(nome) = lower(?)',
      [e.spaceId, e.id, pulito],
    );
    if (altra == null) {
      await db.execute('UPDATE tags SET nome = ? WHERE id = ?', [pulito, e.id]);
      return;
    }
    final destinazione = altra['id'] as String;
    await db.writeTransaction((tx) async {
      final movimenti = await tx.getAll(
        'SELECT transaction_id FROM transaction_tags WHERE tag_id = ? '
        'AND transaction_id NOT IN (SELECT transaction_id FROM transaction_tags WHERE tag_id = ?)',
        [e.id, destinazione],
      );
      for (final m in movimenti) {
        await tx.execute(
          'INSERT INTO transaction_tags (id, space_id, transaction_id, tag_id) VALUES (?, ?, ?, ?)',
          [_uuid.v4(), e.spaceId, m['transaction_id'], destinazione],
        );
      }
      await _elimina(tx.execute, e.id);
    });
  }

  /// Toglie l'etichetta da tutti i movimenti e la elimina.
  Future<void> elimina(String tagId) => db.writeTransaction((tx) => _elimina(tx.execute, tagId));

  Future<void> _elimina(
    Future<Object?> Function(String sql, [List<Object?> parametri]) esegui,
    String tagId,
  ) async {
    await esegui('DELETE FROM transaction_tags WHERE tag_id = ?', [tagId]);
    await esegui('UPDATE tags SET deleted_at = ? WHERE id = ?', [
      DateTime.now().toUtc().toIso8601String(),
      tagId,
    ]);
  }
}
