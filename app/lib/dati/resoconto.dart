import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

extension ResocontoArchivio on Archivio {
  /// Dati del resoconto tra [da] e [a] (compresi), di uno spazio o di tutti.
  Future<Resoconto> resoconto({required DateTime da, required DateTime a, Spazio? spazio}) async {
    final albero = await categorie().first;
    final righe = await db.getAll(
      '''
      SELECT t.data, t.tipo, COALESCE(t.descrizione, '') AS descrizione, t.note,
             COALESCE(s.importo_cent, t.importo_cent) AS importo, s.category_id,
             COALESCE(c.conta_come_spesa, 1) AS conta, sp.nome AS spazio, a.nome AS conto,
             r.nome AS scadenza
      FROM transactions t
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = s.category_id
      LEFT JOIN accounts a ON a.id = t.account_id
      LEFT JOIN spaces sp ON sp.id = t.space_id
      LEFT JOIN recurrences r ON r.id = t.recurrence_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data <= ?
        ${spazio == null ? '' : 'AND t.space_id = ?'}
      ORDER BY t.data, t.created_at
    ''',
      [_data(da), _data(a), ?spazio?.id],
    );
    final scadenze =
        [
          for (final s in await this.scadenze.scadenze().first)
            if (spazio == null || s.spaceId == spazio.id) s,
        ]..sort((x, y) {
          final i = settori.indexOf(x.settore).compareTo(settori.indexOf(y.settore));
          return i != 0 ? i : x.nome.compareTo(y.nome);
        });
    return Resoconto(
      da: da,
      a: a,
      spazio: spazio?.nome ?? 'Tutti gli spazi',
      righe: [
        for (final x in righe)
          RigaResoconto(
            data: DateTime.parse(x['data'] as String),
            tipo: x['tipo'] as String,
            importoCent: x['importo'] as int,
            spazio: x['spazio'] as String? ?? '',
            conto: x['conto'] as String? ?? '',
            descrizione: x['descrizione'] as String,
            note: x['note'] as String?,
            categoria: [
              if (x['category_id'] case final String id)
                for (final c in albero.percorso(id)) c.nome,
            ],
            contaComeSpesa: (x['conta'] as int? ?? 1) == 1,
            scadenza: x['scadenza'] as String?,
          ),
      ],
      scadenze: [
        for (final s in scadenze)
          ScadenzaResoconto(
            settore: s.settore.nome,
            nome: s.nome,
            voce: voceDaCategoria(s.chiaveCategoria)?.nome,
            frequenza: s.descrizioneFrequenza,
            importoCent: s.importoCent,
            mensileCent: s.mensileCent,
            prossima: s.stato.prossima,
            conto: s.conto,
            stimato: s.importoStimato,
          ),
      ],
    );
  }
}
