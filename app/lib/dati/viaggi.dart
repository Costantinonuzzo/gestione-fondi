import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';

const _uuid = Uuid();

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String? _vuoto(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

/// 1.0850 -> "1,085".
String testoCambio(double cambio) => cambio
    .toStringAsFixed(4)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '')
    .replaceAll('.', ',');

/// Un movimento del periodo del viaggio che non ne fa ancora parte.
class MovimentoDaAggiungere {
  const MovimentoDaAggiungere(this.id, this.spaceId, this.data, this.descrizione, this.importoCent);
  final String id;
  final String spaceId;
  final DateTime data;
  final String descrizione;

  /// Positivo per le spese.
  final int importoCent;
}

/// Un viaggio ancora da fare (o in corso) e quanto resta del suo budget.
class ViaggioPrevisto {
  const ViaggioPrevisto({
    required this.viaggio,
    required this.restanteCent,
    required this.giorno,
    this.creato,
  });
  final Viaggio viaggio;
  final int restanteCent;

  /// Quando si conta la spesa: la partenza, o oggi se il viaggio e' gia' cominciato.
  final DateTime giorno;
  final DateTime? creato;

  /// Id con cui compare tra le spese previste (non e' una scadenza).
  String get id => 'viaggio:${viaggio.id}';
  String get nome => 'Viaggio: ${viaggio.nome}';

  /// Una volta sola, il giorno [giorno].
  Frequenza get frequenza => Frequenza(UnitaFrequenza.anno, giorno: giorno.day, mese: giorno.month);

  SpesaDaAccantonare get daAccantonare => SpesaDaAccantonare(
    id: id,
    nome: nome,
    importoCent: restanteCent,
    frequenza: frequenza,
    inizio: giorno,
    fine: giorno,
    prossima: giorno,
    creata: creato,
  );

  ScadenzaPrevista get prevista => ScadenzaPrevista(
    id: id,
    nome: nome,
    importoCent: -restanteCent,
    frequenza: frequenza,
    inizio: giorno,
    fine: giorno,
  );
}

/// Viaggi ed eventi: le spese sono i movimenti con un'etichetta che ha il
/// nome dell'etichetta del viaggio (in qualunque spazio: anche quelle pagate
/// col conto personale durante un viaggio di coppia).
class ArchivioViaggi {
  ArchivioViaggi(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  static const _filtro = '(? IS NULL OR v.space_id IN (SELECT id FROM spaces WHERE tipo = ?))';

  static const _sql = '''
    SELECT v.*, g.nome AS etichetta FROM trips v
    LEFT JOIN tags g ON g.id = v.tag_id
    WHERE v.deleted_at IS NULL''';

  Viaggio? _leggi(Map<String, Object?> x) {
    final dal = DateTime.tryParse(x['dal'] as String? ?? '');
    final al = DateTime.tryParse(x['al'] as String? ?? '');
    if (dal == null || al == null) return null;
    return Viaggio(
      id: x['id'] as String,
      spaceId: x['space_id'] as String,
      nome: x['nome'] as String? ?? '',
      dal: dal,
      al: al,
      budgetCent: x['budget_cent'] as int?,
      valuta: x['valuta'] as String?,
      cambio: (x['cambio'] as num?)?.toDouble(),
      tagId: x['tag_id'] as String?,
      note: x['note'] as String?,
    );
  }

  /// Nome dell'etichetta del viaggio (se l'etichetta e' stata tolta, il nome del viaggio).
  Future<String> _etichetta(Viaggio v) async {
    if (v.tagId == null) return v.nome;
    final r = await archivio.db.getOptional('SELECT nome FROM tags WHERE id = ?', [v.tagId]);
    return r?['nome'] as String? ?? v.nome;
  }

  /// Tutti i viaggi (per gli avvisi).
  Future<List<Viaggio>> elenco() async => [
    for (final x in await archivio.db.getAll('$_sql ORDER BY v.dal DESC')) ?_leggi(x),
  ];

  /// I viaggi della sezione scelta: prima quelli in corso e futuri, poi i passati.
  Stream<List<Viaggio>> viaggi() => archivio.perSezione(
    (tipo) => archivio.db
        .watch(
          '$_sql AND $_filtro ORDER BY v.al < ? , CASE WHEN v.al < ? THEN v.dal END DESC, v.dal',
          parameters: [tipo, tipo, _data(oggi()), _data(oggi())],
          triggerOnTables: const {'trips', 'tags', 'spaces'},
        )
        .map((r) => [for (final x in r) ?_leggi(x)]),
  );

  Stream<Viaggio?> viaggio(String id) => archivio.db
      .watch('$_sql AND v.id = ?', parameters: [id], triggerOnTables: const {'trips', 'tags'})
      .map((r) => r.isEmpty ? null : _leggi(r.first));

  Future<List<SpesaViaggio>> _spese(Viaggio v) async {
    final albero = await archivio.categorie().first;
    final righe = await archivio.db.getAll(
      '''
      SELECT t.id, t.data, COALESCE(t.descrizione, '') AS descrizione, -t.importo_cent AS cent,
             MIN(s.category_id) AS category_id, a.nome AS conto
      FROM transactions t
      JOIN transaction_tags tt ON tt.transaction_id = t.id
      JOIN tags g ON g.id = tt.tag_id AND g.deleted_at IS NULL AND lower(g.nome) = lower(?)
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN accounts a ON a.id = t.account_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo IN ('uscita', 'rimborso')
      GROUP BY t.id
      ''',
      [await _etichetta(v)],
    );
    return [
      for (final x in righe)
        SpesaViaggio(
          transactionId: x['id'] as String,
          data: DateTime.parse(x['data'] as String),
          importoCent: x['cent'] as int,
          descrizione: x['descrizione'] as String,
          categoria: switch (x['category_id']) {
            final String id => albero.percorso(id).firstOrNull?.nome,
            _ => null,
          },
          conto: x['conto'] as String?,
        ),
    ];
  }

  Future<RiepilogoViaggio> riepilogo(Viaggio v) async => RiepilogoViaggio(v, await _spese(v), oggi: oggi());

  /// Viaggi non ancora finiti con un budget: quanto resta da spendere, come
  /// spesa prevista (entra nella previsione del saldo, in "Da mettere da parte"
  /// e nel piano di risparmio). Il giorno e' la partenza, o oggi se e' in corso.
  Future<List<ViaggioPrevisto>> previsti() async {
    final o = oggi();
    final g = DateTime(o.year, o.month, o.day);
    final risultato = <ViaggioPrevisto>[];
    for (final x in await archivio.db.getAll('$_sql AND v.budget_cent > 0 AND v.al >= ?', [_data(g)])) {
      final v = _leggi(x);
      if (v == null) continue;
      final restante = v.budgetCent! - (await riepilogo(v)).totaleCent;
      if (restante <= 0) continue;
      final dal = DateTime(v.dal.year, v.dal.month, v.dal.day);
      risultato.add(
        ViaggioPrevisto(
          viaggio: v,
          restanteCent: restante,
          giorno: dal.isBefore(g) ? g : dal,
          creato: DateTime.tryParse(x['created_at'] as String? ?? '')?.toLocal(),
        ),
      );
    }
    return risultato;
  }

  /// Il riepilogo, aggiornato a ogni movimento o etichetta.
  Stream<RiepilogoViaggio> osservaRiepilogo(Viaggio v) => archivio.db
      .watch(
        'SELECT 1',
        triggerOnTables: const {'transactions', 'transaction_tags', 'tags', 'transaction_splits'},
      )
      .asyncMap((_) => riepilogo(v));

  /// Spese del periodo (con un giorno in piu' prima e dopo) non ancora nel viaggio.
  Stream<List<MovimentoDaAggiungere>> daAggiungere(Viaggio v) => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'transactions', 'transaction_tags', 'tags'})
      .asyncMap((_) async {
        final nome = await _etichetta(v);
        final righe = await archivio.db.getAll(
          '''
          SELECT t.id, t.space_id, t.data, COALESCE(t.descrizione, '') AS descrizione, -t.importo_cent AS cent
          FROM transactions t
          WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'uscita'
            AND t.data >= ? AND t.data <= ?
            AND NOT EXISTS (SELECT 1 FROM transaction_tags tt JOIN tags g ON g.id = tt.tag_id
                            WHERE tt.transaction_id = t.id AND lower(g.nome) = lower(?))
          ORDER BY t.data, t.created_at
          ''',
          [_data(piuGiorni(v.dal, -1)), _data(piuGiorni(v.al, 1)), nome],
        );
        return [
          for (final x in righe)
            MovimentoDaAggiungere(
              x['id'] as String,
              x['space_id'] as String,
              DateTime.parse(x['data'] as String),
              x['descrizione'] as String,
              x['cent'] as int,
            ),
        ];
      });

  /// Mette nel viaggio un movimento (anche di un altro spazio: usa la sua etichetta omonima).
  Future<void> aggiungiMovimento(Viaggio v, {required String transactionId, required String spaceId}) async {
    final e = await archivio.etichette.trovaOCrea(spaceId, await _etichetta(v));
    await archivio.etichette.aggiungi(transactionId: transactionId, etichetta: e);
  }

  /// Toglie un movimento dal viaggio (le altre etichette restano).
  Future<void> togliMovimento(Viaggio v, String transactionId) async {
    final nome = await _etichetta(v);
    await archivio.db.execute(
      'DELETE FROM transaction_tags WHERE transaction_id = ? AND tag_id IN '
      '(SELECT id FROM tags WHERE lower(nome) = lower(?))',
      [transactionId, nome],
    );
  }

  /// Nuovo viaggio con la sua etichetta (dallo stesso nome).
  Future<String> crea({
    required String spaceId,
    required String nome,
    required DateTime dal,
    required DateTime al,
    int? budgetCent,
    String? valuta,
    double? cambio,
    String? note,
  }) async {
    _controlla(nome, dal, al, budgetCent, cambio);
    final etichetta = await archivio.etichette.trovaOCrea(spaceId, nome);
    final id = _uuid.v4();
    await archivio.db.execute(
      'INSERT INTO trips (id, space_id, nome, dal, al, budget_cent, valuta, cambio, tag_id, note, created_by, '
      'created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        spaceId,
        nome.trim(),
        _data(dal),
        _data(al),
        budgetCent,
        valuta == 'EUR' ? null : valuta,
        valuta == null || valuta == 'EUR' ? null : cambio,
        etichetta.id,
        _vuoto(note),
        archivio.utenteId(),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    return id;
  }

  /// Modifica; cambiando il nome si rinomina anche l'etichetta.
  Future<void> modifica(
    Viaggio v, {
    required String nome,
    required DateTime dal,
    required DateTime al,
    int? budgetCent,
    String? valuta,
    double? cambio,
    String? note,
  }) async {
    _controlla(nome, dal, al, budgetCent, cambio);
    if (v.tagId != null && nome.trim() != v.nome.trim()) {
      final r = await archivio.db.getOptional('SELECT id, space_id, nome FROM tags WHERE id = ?', [v.tagId]);
      if (r != null) {
        final vecchio = r['nome'] as String;
        // rinomina l'etichetta in tutti gli spazi (quelle omonime negli altri spazi)
        await archivio.db.execute(
          'UPDATE tags SET nome = ? WHERE lower(nome) = lower(?) AND deleted_at IS NULL',
          [nome.trim(), vecchio],
        );
      }
    }
    await archivio.db.execute(
      'UPDATE trips SET nome = ?, dal = ?, al = ?, budget_cent = ?, valuta = ?, cambio = ?, note = ?, '
      'updated_at = ? WHERE id = ?',
      [
        nome.trim(),
        _data(dal),
        _data(al),
        budgetCent,
        valuta == 'EUR' ? null : valuta,
        valuta == null || valuta == 'EUR' ? null : cambio,
        _vuoto(note),
        DateTime.now().toUtc().toIso8601String(),
        v.id,
      ],
    );
  }

  /// Elimina il viaggio; i movimenti e l'etichetta restano.
  Future<void> elimina(String id) => archivio.db.execute('UPDATE trips SET deleted_at = ? WHERE id = ?', [
    DateTime.now().toUtc().toIso8601String(),
    id,
  ]);

  /// Spesa in contanti (o con un conto) fatta in viaggio, anche in valuta:
  /// salvata in euro col cambio del viaggio, con l'importo originale nelle note.
  Future<String> nuovaSpesa(
    Viaggio v, {
    required String accountId,
    required int importoCent,
    required bool inValuta,
    required DateTime data,
    required String descrizione,
    String? categoryId,
  }) async {
    if (importoCent <= 0) throw ArgumentError('Importo non valido');
    final euro = inValuta && v.conValuta ? v.inEuro(importoCent) : importoCent;
    if (euro <= 0) throw ArgumentError('Importo non valido');
    final nota = inValuta && v.conValuta
        ? 'Pagato ${formattaValuta(importoCent, v.valuta!)} (1 € = ${testoCambio(v.cambio!)} ${v.valuta})'
        : null;
    final id = await archivio.creaMovimento(
      accountId: accountId,
      entrata: false,
      importoCent: euro,
      data: data,
      descrizione: descrizione,
      categoryId: categoryId,
      note: nota,
    );
    final r = await archivio.db.get('SELECT space_id FROM transactions WHERE id = ?', [id]);
    await aggiungiMovimento(v, transactionId: id, spaceId: r['space_id'] as String);
    return id;
  }

  void _controlla(String nome, DateTime dal, DateTime al, int? budgetCent, double? cambio) {
    if (nome.trim().isEmpty) throw ArgumentError('Nome mancante');
    if (al.isBefore(dal)) throw ArgumentError('Il viaggio finisce prima di iniziare');
    if (budgetCent != null && budgetCent <= 0) throw ArgumentError('Budget non valido');
    if (cambio != null && cambio <= 0) throw ArgumentError('Cambio non valido');
  }
}
