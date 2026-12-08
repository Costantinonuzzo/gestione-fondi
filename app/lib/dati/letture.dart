import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

String _giorno(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Letture del contatore di una bolletta (luce, gas, acqua).
extension LettureArchivio on Archivio {
  /// Letture e consumi della scadenza; [unita] vale finche' non c'e' una lettura.
  Stream<AnalisiConsumi> consumi(String recurrenceId, {required String unita, DateTime Function()? oggi}) =>
      db.watch('SELECT 1', triggerOnTables: const {'bill_readings', 'transactions'}).asyncMap((_) async {
        final letture = await db.getAll(
          '''
          SELECT id, data, lettura, unita, costo_unitario_millesimi
          FROM bill_readings
          WHERE recurrence_id = ? AND deleted_at IS NULL AND lettura IS NOT NULL
          ORDER BY data, created_at
          ''',
          [recurrenceId],
        );
        final pagamenti = await db.getAll(
          '''
          SELECT data, importo_cent FROM transactions
          WHERE recurrence_id = ? AND deleted_at IS NULL AND stato = 'registrato'
          ''',
          [recurrenceId],
        );
        final elenco = [
          for (final x in letture)
            LetturaContatore(
              id: x['id'] as String,
              data: DateTime.parse(x['data'] as String),
              lettura: (x['lettura'] as num).toDouble(),
              unita: x['unita'] as String? ?? unita,
              costoUnitarioMillesimi: x['costo_unitario_millesimi'] as int?,
            ),
        ];
        return analizzaConsumi(
          elenco,
          unita: elenco.isEmpty ? unita : elenco.last.unita,
          pagamenti: [
            for (final p in pagamenti)
              (DateTime.parse(p['data'] as String), (p['importo_cent'] as int).abs()),
          ],
          oggi: oggi?.call(),
        );
      });

  Future<void> aggiungiLettura({
    required String spaceId,
    required String recurrenceId,
    required DateTime data,
    required double lettura,
    required String unita,
    int? costoUnitarioMillesimi,
  }) async {
    if (lettura < 0 || lettura.isNaN) throw ArgumentError('La lettura non può essere negativa.');
    if (!unitaContatore.contains(unita)) throw ArgumentError('Unità non valida: $unita');
    if (costoUnitarioMillesimi != null && costoUnitarioMillesimi < 0) {
      throw ArgumentError('Il prezzo non può essere negativo.');
    }
    final adesso = DateTime.now().toUtc().toIso8601String();
    await db.execute(
      'INSERT INTO bill_readings (id, space_id, recurrence_id, data, lettura, unita, costo_unitario_millesimi, '
      'created_at, updated_at) VALUES (uuid(), ?, ?, ?, ?, ?, ?, ?, ?)',
      [spaceId, recurrenceId, _giorno(data), lettura, unita, costoUnitarioMillesimi, adesso, adesso],
    );
  }

  Future<void> eliminaLettura(String id) {
    final adesso = DateTime.now().toUtc().toIso8601String();
    return db.execute('UPDATE bill_readings SET deleted_at = ?, updated_at = ? WHERE id = ?', [
      adesso,
      adesso,
      id,
    ]);
  }
}
