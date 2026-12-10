import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Com'e' di solito ogni mese dell'anno: dalle uscite degli ultimi 36 mesi
/// interi (il mese in corso e il primo mese parziale restano fuori).
class ArchivioStagionalita {
  ArchivioStagionalita(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;
  final Archivio archivio;
  final DateTime Function() oggi;

  static const mesiStorico = 36;

  /// Con [tipoSpazio] ('personale' o 'condiviso') solo quei conti; null = tutti.
  Future<Stagionalita?> calcola({String? tipoSpazio}) async {
    final adesso = oggi();
    final meseCorrente = DateTime(adesso.year, adesso.month);
    final da = DateTime(meseCorrente.year, meseCorrente.month - mesiStorico);
    final db = archivio.db;
    final parziale = await archivio.meseParziale();
    const filtro = ' AND (? IS NULL OR t.space_id IN (SELECT id FROM spaces WHERE tipo = ?))';
    final uscite = <String, int>{};
    for (final x in await db.getAll(
      '''
      SELECT substr(t.data, 1, 7) AS mese, $sqlTotali
      FROM transactions t
      $sqlUnioneCategorie
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data < ?$filtro
      GROUP BY mese
      ''',
      [_data(da), _data(meseCorrente), tipoSpazio, tipoSpazio],
    )) {
      final mese = x['mese'] as String;
      if (mese == parziale) continue;
      uscite[mese] = x['uscite'] as int;
    }
    // spese per categoria di secondo livello, come nei consigli
    final categorie = <String, Map<String, int>>{};
    for (final x in await db.getAll(
      '''
      SELECT substr(t.data, 1, 7) AS mese,
        CASE c.livello WHEN 3 THEN c.parent_id WHEN 2 THEN c.id END AS categoria,
        -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS spesa
      FROM transactions t
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato'
        AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
        AND COALESCE(c.conta_come_spesa, 1) = 1$filtro
      GROUP BY mese, categoria
      ''',
      [_data(da), _data(meseCorrente), tipoSpazio, tipoSpazio],
    )) {
      if (x['categoria'] case final String c) {
        final spesa = x['spesa'] as int;
        (categorie[x['mese'] as String] ??= {}).update(c, (v) => v + spesa, ifAbsent: () => spesa);
      }
    }
    return calcolaStagionalita(uscitePerMese: uscite, categoriePerMese: categorie);
  }

  /// Per la sezione scelta (Tutto, Personale, Coppia), aggiornata a ogni movimento.
  Stream<Stagionalita?> osserva() => archivio.perSezione(
    (tipo) => archivio.db
        .watch(
          'SELECT 1',
          triggerOnTables: const {'transactions', 'transaction_splits', 'categories', 'spaces'},
        )
        .asyncMap((_) => calcola(tipoSpazio: tipo)),
  );

  /// Nomi completi delle categorie di secondo livello ("casa › utenze").
  Future<Map<String, String>> nomiCategorie() async {
    final albero = await archivio.categorie().first;
    return {
      for (final c in albero.perId.values)
        if (c.livello == 2) c.id: albero.nomeCompleto(c.id),
    };
  }
}
