import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

const _filtro = ' AND (? IS NULL OR t.space_id IN (SELECT id FROM spaces WHERE tipo = ?))';

/// Un movimento del giorno toccato nel calendario.
class SpesaDelGiorno {
  const SpesaDelGiorno(this.id, this.descrizione, this.importoCent, this.categoria, {this.fissa = false});
  final String id;
  final String descrizione;

  /// Positivo per le spese, negativo per i rimborsi.
  final int importoCent;
  final String? categoria;
  final bool fissa;
}

extension FlussoArchivio on Archivio {
  /// Da dove arrivano e dove vanno i soldi tra [da] e [a] (esclusa), nella sezione scelta.
  /// Entrate per categoria, spese per macro-categoria, versamenti nei risparmi a parte.
  Stream<FlussoSoldi> flusso({required DateTime da, required DateTime a}) => perSezione(
    (tipo) => db
        .watch('SELECT 1', triggerOnTables: const {'transactions', 'transaction_splits', 'categories'})
        .asyncMap((_) async {
          final albero = await categorie().first;
          final righe = await db.getAll(
            '''
            SELECT t.tipo, s.category_id, COALESCE(c.conta_come_spesa, 1) AS conta,
                   SUM(COALESCE(s.importo_cent, t.importo_cent)) AS cent
            FROM transactions t
            LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
            LEFT JOIN categories c ON c.id = s.category_id
            WHERE t.deleted_at IS NULL AND t.stato = 'registrato'
              AND t.tipo IN ('entrata', 'uscita', 'rimborso') AND t.data >= ? AND t.data < ?$_filtro
            GROUP BY t.tipo, s.category_id, conta
            ''',
            [_data(da), _data(a), tipo, tipo],
          );
          final entrate = <String, int>{};
          final spese = <String, int>{};
          var accantonato = 0;
          for (final x in righe) {
            final id = x['category_id'] as String?;
            final cent = x['cent'] as int? ?? 0;
            if (x['tipo'] == 'entrata') {
              final nome = id == null ? 'Senza categoria' : (albero.perId[id]?.nome ?? 'Senza categoria');
              entrate.update(nome, (v) => v + cent, ifAbsent: () => cent);
            } else if (x['conta'] == 0) {
              accantonato -= cent;
            } else {
              final radice = id == null ? null : albero.percorso(id).firstOrNull;
              final nome = radice?.nome ?? 'Senza categoria';
              spese.update(nome, (v) => v - cent, ifAbsent: () => -cent);
            }
          }
          return calcolaFlusso(entrate: entrate, spese: spese, accantonatoCent: accantonato);
        }),
  );

  /// Spese giorno per giorno del [mese]; [senzaFisse] toglie quelle delle scadenze (affitto, bollette...).
  Stream<CalendarioSpese> calendario(DateTime mese, {bool senzaFisse = false}) => perSezione(
    (tipo) => db
        .watch('SELECT 1', triggerOnTables: const {'transactions', 'transaction_splits', 'categories'})
        .asyncMap((_) async {
          final righe = await db.getAll(
            '''
            SELECT CAST(substr(t.data, 9, 2) AS INTEGER) AS giorno,
                   -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS cent, COUNT(DISTINCT t.id) AS n
            FROM transactions t
            LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
            LEFT JOIN categories c ON c.id = s.category_id
            WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo IN ('uscita', 'rimborso')
              AND COALESCE(c.conta_come_spesa, 1) = 1 AND t.data >= ? AND t.data < ?
              ${senzaFisse ? 'AND t.recurrence_id IS NULL' : ''}$_filtro
            GROUP BY giorno
            ''',
            [_data(DateTime(mese.year, mese.month)), _data(DateTime(mese.year, mese.month + 1)), tipo, tipo],
          );
          return calendarioSpese(mese, {
            for (final x in righe) x['giorno'] as int: (x['cent'] as int? ?? 0, x['n'] as int? ?? 0),
          });
        }),
  );

  /// Le spese di un giorno, dalla piu' grande.
  Future<List<SpesaDelGiorno>> speseDelGiorno(DateTime giorno, {bool senzaFisse = false}) async {
    final tipo = (await sezione().first).tipoSpazio;
    final albero = await categorie().first;
    final righe = await db.getAll(
      '''
      SELECT t.id, COALESCE(t.descrizione, '') AS descrizione, -t.importo_cent AS cent,
             MIN(s.category_id) AS category_id, t.recurrence_id
      FROM transactions t
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo IN ('uscita', 'rimborso')
        AND COALESCE(c.conta_come_spesa, 1) = 1 AND t.data = ?
        ${senzaFisse ? 'AND t.recurrence_id IS NULL' : ''}$_filtro
      GROUP BY t.id
      ORDER BY cent DESC
      ''',
      [_data(giorno), tipo, tipo],
    );
    return [
      for (final x in righe)
        SpesaDelGiorno(
          x['id'] as String,
          x['descrizione'] as String,
          x['cent'] as int,
          switch (x['category_id']) {
            final String id => albero.perId[id]?.nome,
            _ => null,
          },
          fissa: x['recurrence_id'] != null,
        ),
    ];
  }
}
