import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Chiave della spesa senza categoria nota.
const idSenzaCategoria = '';

/// Totali e spese per categoria, mese per mese, della sezione scelta.
class DatiAnalisi {
  const DatiAnalisi({
    required this.totali,
    required this.macro,
    required this.categorie,
    required this.albero,
    this.meseParziale,
  });

  /// Mesi con movimenti (chiave [chiaveMese]).
  final Map<String, TotaliAnalisi> totali;

  /// Primo mese con movimenti se e' cominciato a meta' (chiave [chiaveMese]):
  /// racconta un pezzo di mese e non fa media.
  final String? meseParziale;

  /// Spesa netta per macro-categoria ([idSenzaCategoria] = senza categoria).
  final Map<String, Map<String, int>> macro;

  /// Spesa netta per categoria esatta (anche sottocategorie).
  final Map<String, Map<String, int>> categorie;
  final AlberoCategorie albero;

  String nome(String id) =>
      id == idSenzaCategoria ? 'Senza categoria' : (albero.perId[id]?.nome ?? 'Categoria');

  /// Spesa di un ramo (la categoria e le sue sottocategorie) mese per mese.
  Map<String, int> ramo(String id) {
    final out = <String, int>{};
    for (final e in categorie.entries) {
      var somma = 0;
      for (final c in e.value.entries) {
        final dentro = id == idSenzaCategoria
            ? c.key == idSenzaCategoria
            : c.key != idSenzaCategoria && albero.percorso(c.key).any((p) => p.id == id);
        if (dentro) somma += c.value;
      }
      if (somma != 0) out[e.key] = somma;
    }
    return out;
  }
}

extension AnalisiArchivio on Archivio {
  /// Dati dei mesi tra [da] e [a] (compresi), aggiornati a ogni modifica.
  Stream<DatiAnalisi> analisi({required DateTime da, required DateTime a}) {
    final inizio = _data(DateTime(da.year, da.month));
    final fine = _data(DateTime(a.year, a.month + 1));
    return perSezione(
      (tipo) => db
          .watch('SELECT 1', triggerOnTables: const {'transactions', 'transaction_splits', 'categories'})
          .asyncMap((_) async {
            final albero = await categorie().first;
            final parziale = await meseParziale();
            final filtro = ' AND (? IS NULL OR t.space_id IN (SELECT id FROM spaces WHERE tipo = ?))';
            final totali = await db.getAll(
              '''
              SELECT substr(t.data, 1, 7) AS mese, $sqlTotali
              FROM transactions t
              $sqlUnioneCategorie
              WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data < ?$filtro
              GROUP BY mese
              ''',
              [inizio, fine, tipo, tipo],
            );
            final spese = await db.getAll(
              '''
              SELECT substr(t.data, 1, 7) AS mese, s.category_id,
                     -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS spesa
              FROM transactions t
              LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
              LEFT JOIN categories c ON c.id = s.category_id
              WHERE t.deleted_at IS NULL AND t.stato = 'registrato'
                AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
                AND COALESCE(c.conta_come_spesa, 1) = 1$filtro
              GROUP BY mese, s.category_id
              ''',
              [inizio, fine, tipo, tipo],
            );
            final macro = <String, Map<String, int>>{};
            final esatte = <String, Map<String, int>>{};
            for (final x in spese) {
              final mese = x['mese'] as String;
              final id = x['category_id'] as String? ?? idSenzaCategoria;
              final valore = x['spesa'] as int;
              final percorso = id == idSenzaCategoria ? const <Categoria>[] : albero.percorso(id);
              final m = percorso.isEmpty ? idSenzaCategoria : percorso.first.id;
              (macro[mese] ??= {}).update(m, (v) => v + valore, ifAbsent: () => valore);
              (esatte[mese] ??= {}).update(id, (v) => v + valore, ifAbsent: () => valore);
            }
            return DatiAnalisi(
              totali: {
                for (final x in totali)
                  x['mese'] as String: TotaliAnalisi(
                    x['entrate'] as int,
                    x['uscite'] as int,
                    accantonatoCent: x['accantonato'] as int,
                  ),
              },
              macro: macro,
              categorie: esatte,
              albero: albero,
              meseParziale: parziale,
            );
          }),
    );
  }
}
