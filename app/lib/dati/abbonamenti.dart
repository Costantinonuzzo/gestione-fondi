import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

extension AbbonamentiArchivio on Archivio {
  /// Controllo di abbonamenti e spese fisse della sezione scelta, aggiornato a ogni modifica.
  Stream<ControlloAbbonamenti> controlloAbbonamenti({DateTime Function()? oggi}) => perSezione(
    (tipo) => db
        .watch('SELECT 1', triggerOnTables: const {'recurrences', 'transactions', 'spaces', 'categories'})
        .asyncMap((_) async {
          final albero = await categorie().first;
          final pagamenti = <String, List<(DateTime, int)>>{};
          for (final x in await db.getAll('''
            SELECT recurrence_id, data, importo_cent FROM transactions
            WHERE recurrence_id IS NOT NULL AND deleted_at IS NULL AND stato = 'registrato'
            ORDER BY data
          ''')) {
            final d = DateTime.tryParse(x['data'] as String? ?? '');
            if (d == null) continue;
            (pagamenti[x['recurrence_id'] as String] ??= []).add((d, -(x['importo_cent'] as int)));
          }
          final voci = <VoceAbbonamento>[];
          for (final x in await db.getAll(
            '''
            SELECT r.id, r.nome, r.tipo, r.importo_cent, r.importo_stimato, r.rrule, r.category_id, s.nome AS spazio,
                   s.tipo AS tipo_spazio
            FROM recurrences r JOIN spaces s ON s.id = r.space_id
            WHERE r.deleted_at IS NULL AND COALESCE(r.attiva, 1) = 1 AND (? IS NULL OR s.tipo = ?)
              AND (r.data_fine IS NULL OR r.data_fine > r.data_inizio)
            ''',
            [tipo, tipo],
          )) {
            final Frequenza f;
            try {
              f = Frequenza.daRrule(x['rrule'] as String? ?? '');
            } on FormatException {
              continue;
            }
            final categoria = x['category_id'] as String?;
            voci.add(
              VoceAbbonamento(
                id: x['id'] as String,
                nome: x['nome'] as String? ?? '',
                tipo: x['tipo'] as String? ?? 'altro',
                importoCent: x['importo_cent'] as int? ?? 0,
                frequenza: f,
                spazio: x['tipo_spazio'] == 'condiviso' ? x['spazio'] as String? : 'Personale',
                categoryId: categoria,
                nomeCategoria: categoria == null ? null : albero.perId[categoria]?.nome,
                pagamenti: pagamenti[x['id']] ?? const [],
                importoStimato: (x['importo_stimato'] as int? ?? 0) == 1,
              ),
            );
          }
          return controllaAbbonamenti(voci, oggi: (oggi ?? DateTime.now)());
        }),
  );
}
