import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';

const _uuid = Uuid();

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Soldi con gli amici: chi ti deve quanto e quanto devi tu.
class ArchivioAmici {
  ArchivioAmici(this.archivio);

  final Archivio archivio;

  static const _sql =
      'SELECT * FROM friend_loans WHERE deleted_at IS NULL ORDER BY data DESC, created_at DESC';

  Prestito? _leggi(Map<String, Object?> x) {
    final data = DateTime.tryParse(x['data'] as String? ?? '');
    if (data == null) return null;
    return Prestito(
      id: x['id'] as String,
      spaceId: x['space_id'] as String,
      persona: x['persona'] as String? ?? '',
      importoCent: x['importo_cent'] as int? ?? 0,
      restituitoCent: x['restituito_cent'] as int? ?? 0,
      data: data,
      descrizione: x['descrizione'] as String?,
      transactionId: x['transaction_id'] as String?,
      promemoria: DateTime.tryParse(x['promemoria'] as String? ?? ''),
      saldatoIl: DateTime.tryParse(x['saldato_il'] as String? ?? ''),
    );
  }

  /// Tutti i prestiti (aperti e saldati), dal piu' recente.
  Future<List<Prestito>> elenco() async => [for (final x in await archivio.db.getAll(_sql)) ?_leggi(x)];

  Stream<List<Prestito>> prestiti() => archivio.db
      .watch(_sql, triggerOnTables: const {'friend_loans'})
      .map((r) => [for (final x in r) ?_leggi(x)]);

  /// Prestiti nati da un movimento del conto [contoId] (dati o ricevuti in contanti).
  Future<List<Prestito>> delConto(String contoId) async => [
    for (final x in await archivio.db.getAll(
      'SELECT f.* FROM friend_loans f JOIN transactions t ON t.id = f.transaction_id '
      'WHERE t.account_id = ? AND f.deleted_at IS NULL ORDER BY f.data DESC, f.created_at DESC',
      [contoId],
    ))
      ?_leggi(x),
  ];

  /// Nomi gia' usati, per proporli mentre si scrive.
  Future<List<String>> persone() async {
    final r = await archivio.db.getAll(
      'SELECT persona, MAX(data) AS ultima FROM friend_loans WHERE deleted_at IS NULL '
      'GROUP BY lower(trim(persona)) ORDER BY ultima DESC',
    );
    return [for (final x in r) (x['persona'] as String).trim()];
  }

  /// [importoCent] positivo se l'amico ti deve, negativo se devi tu.
  Future<String> aggiungi({
    required String spaceId,
    required String persona,
    required int importoCent,
    required DateTime data,
    String? descrizione,
    String? transactionId,
    DateTime? promemoria,
  }) async {
    if (importoCent == 0) throw ArgumentError('Importo non valido');
    if (persona.trim().isEmpty) throw ArgumentError('Persona mancante');
    final id = _uuid.v4();
    await archivio.db.execute(
      'INSERT INTO friend_loans (id, space_id, persona, importo_cent, restituito_cent, data, descrizione, '
      'transaction_id, promemoria, created_by, created_at) VALUES (?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?)',
      [
        id,
        spaceId,
        persona.trim(),
        importoCent,
        _data(data),
        descrizione == null || descrizione.trim().isEmpty ? null : descrizione.trim(),
        transactionId,
        promemoria == null ? null : _data(promemoria),
        archivio.utenteId(),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    return id;
  }

  /// Segna che sono tornati [cent] (tutto quello che manca se null). Quando
  /// non manca piu' nulla il prestito e' saldato.
  Future<void> restituito(Prestito p, {int? cent, DateTime? il}) async {
    final manca = p.restanteCent.abs();
    final tornati = (cent ?? manca).clamp(0, manca);
    final totale = p.restituitoCent + tornati;
    final saldato = totale >= p.importoCent.abs();
    await archivio.db.execute(
      'UPDATE friend_loans SET restituito_cent = ?, saldato_il = ?, updated_at = ? WHERE id = ?',
      [totale, saldato ? _data(il ?? DateTime.now()) : null, DateTime.now().toUtc().toIso8601String(), p.id],
    );
  }

  /// Nuova data per il promemoria (null = nessuno).
  Future<void> impostaPromemoria(String id, DateTime? quando) => archivio.db.execute(
    'UPDATE friend_loans SET promemoria = ?, updated_at = ? WHERE id = ?',
    [quando == null ? null : _data(quando), DateTime.now().toUtc().toIso8601String(), id],
  );

  static const _viste = 'restituzioni_viste';

  /// Entrate gia' confermate o scartate come restituzioni (su questo dispositivo).
  Future<Set<String>> _entrateViste() async {
    final r = await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_viste]);
    final v = r?['valore'] as String? ?? '';
    return {
      for (final x in v.split(','))
        if (x.isNotEmpty) x,
    };
  }

  Future<void> _segnaVista(String id) async {
    final viste = [...await _entrateViste(), id];
    // bastano le ultime: le entrate vecchie escono comunque dalla finestra
    final tenute = viste.length > 300 ? viste.sublist(viste.length - 300) : viste;
    await archivio.db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_viste]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [_viste, tenute.join(',')]);
    });
  }

  /// Entrate che sembrano restituzioni dei prestiti aperti (ultimi 90 giorni).
  Future<List<Restituzione>> restituzioni() async {
    final prestiti = await elenco();
    if (!prestiti.any((p) => p.aperto && p.tiDeve)) return const [];
    final o = DateTime.now();
    final r = await archivio.db.getAll(
      '''
      SELECT id, data, importo_cent, COALESCE(descrizione, '') || ' ' || COALESCE(note, '') AS testo
      FROM transactions
      WHERE deleted_at IS NULL AND stato = 'registrato' AND tipo IN ('entrata', 'rimborso')
        AND importo_cent > 0 AND data >= ?
      ''',
      [_data(DateTime(o.year, o.month, o.day - 90))],
    );
    return trovaRestituzioni(prestiti, [
      for (final x in r)
        if (DateTime.tryParse(x['data'] as String? ?? '') case final DateTime d)
          EntrataRecente(
            id: x['id'] as String,
            data: d,
            importoCent: x['importo_cent'] as int,
            descrizione: (x['testo'] as String).trim(),
          ),
    ], escluse: await _entrateViste());
  }

  /// Si aggiornano quando arrivano movimenti o cambiano i prestiti.
  Stream<List<Restituzione>> osservaRestituzioni() => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'transactions', 'friend_loans', 'impostazioni'})
      .asyncMap((_) => restituzioni());

  /// L'entrata e' davvero la restituzione: si segna come tornata.
  Future<void> confermaRestituzione(Restituzione r) async {
    await _segnaVista(r.entrata.id);
    await restituito(r.prestito, cent: r.importoCent, il: r.entrata.data);
  }

  /// Non e' una restituzione: non viene piu' proposta.
  Future<void> scartaRestituzione(Restituzione r) => _segnaVista(r.entrata.id);

  Future<void> elimina(String id) => archivio.db.execute(
    'UPDATE friend_loans SET deleted_at = ? WHERE id = ?',
    [DateTime.now().toUtc().toIso8601String(), id],
  );
}
