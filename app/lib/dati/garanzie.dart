import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';

const _uuid = Uuid();

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Garanzie dei prodotti comprati e proposte dagli acquisti durevoli.
class ArchivioGaranzie {
  ArchivioGaranzie(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  /// Movimenti per cui si e' detto "nessuna garanzia" (solo su questo dispositivo).
  static const _scartate = 'garanzie_scartate';

  static const _filtro = '(? IS NULL OR space_id IN (SELECT id FROM spaces WHERE tipo = ?))';

  Garanzia? _leggi(Map<String, Object?> x) {
    final acquisto = DateTime.tryParse(x['data_acquisto'] as String? ?? '');
    final scadenza = DateTime.tryParse(x['scadenza'] as String? ?? '');
    if (acquisto == null || scadenza == null) return null;
    return Garanzia(
      id: x['id'] as String,
      spaceId: x['space_id'] as String,
      prodotto: x['prodotto'] as String? ?? '',
      negozio: x['negozio'] as String?,
      dataAcquisto: acquisto,
      scadenza: scadenza,
      transactionId: x['transaction_id'] as String?,
      note: x['note'] as String?,
    );
  }

  /// Tutte le garanzie, di tutti gli spazi (per gli avvisi).
  Future<List<Garanzia>> elenco() async => [
    for (final x in await archivio.db.getAll(
      'SELECT * FROM warranties WHERE deleted_at IS NULL ORDER BY scadenza',
    ))
      ?_leggi(x),
  ];

  /// Le garanzie della sezione scelta, dalla prima che scade.
  Stream<List<Garanzia>> garanzie() => archivio.perSezione(
    (tipo) => archivio.db
        .watch(
          'SELECT * FROM warranties WHERE deleted_at IS NULL AND $_filtro ORDER BY scadenza, prodotto',
          parameters: [tipo, tipo],
          triggerOnTables: const {'warranties', 'spaces'},
        )
        .map((r) => [for (final x in r) ?_leggi(x)]),
  );

  /// La garanzia collegata a un movimento, se c'e'.
  Stream<Garanzia?> diMovimento(String transactionId) => archivio.db
      .watch(
        'SELECT * FROM warranties WHERE deleted_at IS NULL AND transaction_id = ? LIMIT 1',
        parameters: [transactionId],
        triggerOnTables: const {'warranties'},
      )
      .map((r) => r.isEmpty ? null : _leggi(r.first));

  Future<Set<String>> _leggiScartate() async {
    final r = await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_scartate]);
    final v = r?['valore'] as String?;
    if (v == null) return {};
    try {
      return {for (final x in jsonDecode(v) as List) x as String};
    } on FormatException {
      return {};
    }
  }

  /// Acquisti durevoli degli ultimi 24 mesi senza garanzia, nella sezione scelta.
  Stream<List<AcquistoDurevole>> proposte() => archivio.perSezione(
    (tipo) => archivio.db
        .watch(
          'SELECT 1',
          triggerOnTables: const {
            'transactions',
            'transaction_splits',
            'warranties',
            'attachments',
            'impostazioni',
          },
        )
        .asyncMap((_) => _proposte(tipo)),
  );

  Future<List<AcquistoDurevole>> _proposte(String? tipo) async {
    final o = oggi();
    final limite = scadenzaGaranzia(DateTime(o.year, o.month, o.day), mesi: -mesiGaranziaLegale);
    const filtroT = '(? IS NULL OR t.space_id IN (SELECT id FROM spaces WHERE tipo = ?))';
    final righe = await archivio.db.getAll(
      '''
      SELECT t.id, t.space_id, t.data, t.descrizione, -t.importo_cent AS importo,
             COALESCE(c.chiave, p.chiave) AS chiave, c.nome AS categoria,
             EXISTS (SELECT 1 FROM attachments a WHERE a.transaction_id = t.id AND a.deleted_at IS NULL)
               AS scontrino
      FROM transactions t
      JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      JOIN categories c ON c.id = s.category_id
      LEFT JOIN categories p ON p.id = c.parent_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'uscita' AND t.data >= ?
        AND t.importo_cent <= ? AND $filtroT
      ORDER BY t.data DESC
      ''',
      [_data(limite), -minimoGaranziaCent, tipo, tipo],
    );
    final coperti = {
      for (final x in await archivio.db.getAll(
        'SELECT transaction_id FROM warranties WHERE deleted_at IS NULL AND transaction_id IS NOT NULL',
      ))
        x['transaction_id'] as String,
    };
    final visti = <String>{};
    return acquistiDaProporre(
      [
        for (final x in righe)
          if (eDurevole(x['chiave'] as String?) && visti.add(x['id'] as String))
            AcquistoDurevole(
              transactionId: x['id'] as String,
              spaceId: x['space_id'] as String,
              descrizione: (x['descrizione'] as String? ?? '').trim(),
              data: DateTime.parse(x['data'] as String),
              importoCent: x['importo'] as int,
              categoria: x['categoria'] as String?,
              conScontrino: (x['scontrino'] as int? ?? 0) != 0,
            ),
      ],
      giaCoperti: coperti,
      scartati: await _leggiScartate(),
      oggi: o,
    );
  }

  /// "Nessuna garanzia" per questo acquisto: non viene piu' proposto.
  Future<void> scarta(String transactionId) async {
    final s = await _leggiScartate()
      ..add(transactionId);
    await archivio.db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_scartate]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
        _scartate,
        jsonEncode(s.toList()..sort()),
      ]);
    });
  }

  Future<String> aggiungi({
    required String spaceId,
    required String prodotto,
    required DateTime dataAcquisto,
    required DateTime scadenza,
    String? negozio,
    String? transactionId,
    String? note,
  }) async {
    if (prodotto.trim().isEmpty) throw ArgumentError('Prodotto mancante');
    if (scadenza.isBefore(dataAcquisto)) throw ArgumentError('La scadenza e\' prima dell\'acquisto');
    final id = _uuid.v4();
    await archivio.db.execute(
      'INSERT INTO warranties (id, space_id, transaction_id, prodotto, negozio, data_acquisto, scadenza, note, '
      'created_by, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        spaceId,
        transactionId,
        prodotto.trim(),
        _vuoto(negozio),
        _data(dataAcquisto),
        _data(scadenza),
        _vuoto(note),
        archivio.utenteId(),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    return id;
  }

  Future<void> modifica(
    String id, {
    required String prodotto,
    required DateTime dataAcquisto,
    required DateTime scadenza,
    String? negozio,
    String? note,
  }) async {
    if (prodotto.trim().isEmpty) throw ArgumentError('Prodotto mancante');
    if (scadenza.isBefore(dataAcquisto)) throw ArgumentError('La scadenza e\' prima dell\'acquisto');
    await archivio.db.execute(
      'UPDATE warranties SET prodotto = ?, negozio = ?, data_acquisto = ?, scadenza = ?, note = ?, updated_at = ? '
      'WHERE id = ?',
      [
        prodotto.trim(),
        _vuoto(negozio),
        _data(dataAcquisto),
        _data(scadenza),
        _vuoto(note),
        DateTime.now().toUtc().toIso8601String(),
        id,
      ],
    );
  }

  Future<void> elimina(String id) => archivio.db.execute(
    'UPDATE warranties SET deleted_at = ? WHERE id = ?',
    [DateTime.now().toUtc().toIso8601String(), id],
  );
}

String? _vuoto(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
