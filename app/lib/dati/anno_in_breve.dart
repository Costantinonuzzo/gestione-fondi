import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';
import 'piani.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "Il tuo anno" con i nomi delle categorie.
class IlTuoAnno {
  const IlTuoAnno(this.dati, this.albero);
  final AnnoInBreve dati;
  final AlberoCategorie albero;

  /// Nome della macro-categoria ('' = senza categoria).
  String nome(String id) => id.isEmpty ? 'Senza categoria' : albero.perId[id]?.nome ?? 'Categoria';
}

/// Legge i dati per "Il tuo anno" su tutti i conti: totali e categorie
/// dell'anno e di quello prima, spese singole, abbonamenti, patrimonio e
/// obiettivi raggiunti.
class ArchivioAnnoInBreve {
  ArchivioAnnoInBreve(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  Stream<IlTuoAnno> osserva(int anno) => archivio.db
      .watch(
        'SELECT 1',
        triggerOnTables: const {'transactions', 'transaction_splits', 'categories', 'accounts', 'goals'},
      )
      .asyncMap((_) => calcola(anno));

  /// Solo i totali mese per mese (una lettura): per il riquadro del cruscotto,
  /// che si aggiorna a ogni movimento e non deve rallentare il resto.
  Stream<AnnoInBreve> osservaInBreve(int anno) => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'transactions', 'transaction_splits', 'categories'})
      .asyncMap(
        (_) async => calcolaAnnoInBreve(
          DatiAnnoInBreve(
            resoconto: resocontoAnno(anno, totali: await _totali(anno), categorie: const {}),
            oggi: oggi(),
            spese: const [],
            abbonamentiCent: 0,
          ),
        ),
      );

  Future<Map<String, TotaliAnalisi>> _totali(int anno) async => {
    for (final x in await archivio.db.getAll(
      '''
      SELECT substr(t.data, 1, 7) AS mese, $sqlTotali
      FROM transactions t
      $sqlUnioneCategorie
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data < ?
      GROUP BY mese
    ''',
      [_data(DateTime(anno - 1)), _data(DateTime(anno + 1))],
    ))
      x['mese'] as String: TotaliAnalisi(
        x['entrate'] as int,
        x['uscite'] as int,
        accantonatoCent: x['accantonato'] as int,
      ),
  };

  Future<IlTuoAnno> calcola(int anno) async {
    final db = archivio.db;
    final albero = await archivio.categorie().first;
    final da = _data(DateTime(anno - 1));
    final a = _data(DateTime(anno + 1));

    final totali = await _totali(anno);

    // spese per macro-categoria, mese per mese (come in Analisi)
    final categorie = <String, Map<String, int>>{};
    for (final x in await db.getAll(
      '''
      SELECT substr(t.data, 1, 7) AS mese, s.category_id, -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS spesa
      FROM transactions t
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo IN ('uscita', 'rimborso')
        AND t.data >= ? AND t.data < ? AND COALESCE(c.conta_come_spesa, 1) = 1
      GROUP BY mese, s.category_id
    ''',
      [da, a],
    )) {
      final id = x['category_id'] as String?;
      final percorso = id == null ? const <Categoria>[] : albero.percorso(id);
      final macro = percorso.isEmpty ? '' : percorso.first.id;
      final v = x['spesa'] as int;
      (categorie[x['mese'] as String] ??= {}).update(macro, (t) => t + v, ifAbsent: () => v);
    }

    final spese = [
      for (final x in await db.getAll(
        '''
        SELECT t.data, -t.importo_cent AS importo, COALESCE(t.descrizione, '') AS descrizione,
               MIN(s.category_id) AS categoria
        FROM transactions t
        LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
        LEFT JOIN categories c ON c.id = s.category_id
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'uscita'
          AND t.data >= ? AND t.data < ? AND COALESCE(c.conta_come_spesa, 1) = 1
        GROUP BY t.id
      ''',
        [_data(DateTime(anno)), a],
      ))
        if (DateTime.tryParse(x['data'] as String? ?? '') case final DateTime d)
          SpesaAnno(
            data: d,
            importoCent: x['importo'] as int,
            descrizione: x['descrizione'] as String,
            categoryId: x['categoria'] as String?,
          ),
    ];

    final abbonamenti =
        (await db.get(
              '''
      SELECT COALESCE(-SUM(t.importo_cent), 0) AS totale
      FROM transactions t JOIN recurrences r ON r.id = t.recurrence_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND r.tipo = 'abbonamento'
        AND t.importo_cent < 0 AND t.data >= ? AND t.data < ?
    ''',
              [_data(DateTime(anno)), a],
            ))['totale']
            as int;

    final adesso = oggi();
    final oggiG = DateTime(adesso.year, adesso.month, adesso.day);
    final fineAnno = DateTime(anno, 12, 31);
    final fine = oggiG.isBefore(fineAnno) ? oggiG : fineAnno;
    int? inizioPatrimonio, finePatrimonio;
    if (!fine.isBefore(DateTime(anno))) {
      final p = await archivio.patrimonio.calcola(dal: DateTime(anno), al: fine);
      inizioPatrimonio = p.iniziale;
      finePatrimonio = p.attuale;
    }

    final obiettivi = await ArchivioPiani(archivio, oggi: oggi).elencoObiettivi();

    final r = calcolaAnnoInBreve(
      DatiAnnoInBreve(
        resoconto: resocontoAnno(anno, totali: totali, categorie: categorie),
        oggi: adesso,
        spese: spese,
        abbonamentiCent: abbonamenti,
        patrimonioInizioCent: inizioPatrimonio,
        patrimonioFineCent: finePatrimonio,
        obiettiviRaggiunti: [
          for (final o in obiettivi)
            if (o.andamento.raggiunto && o.andamento.obiettivoCent > 0) o.nome,
        ],
      ),
    );
    return IlTuoAnno(r, albero);
  }
}
