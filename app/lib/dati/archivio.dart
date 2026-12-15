import 'dart:async';

import 'package:fondi_core/fondi_core.dart';
import 'package:powersync/powersync.dart';
import 'package:uuid/uuid.dart';

import 'accantonamenti.dart';
import 'amici.dart';
import 'garanzie.dart';
import 'viaggi.dart';
import 'avvisi.dart';
import 'consigli.dart';
import 'giacenze.dart';
import 'interessi_deposito.dart';
import 'cambi.dart';
import 'contanti.dart';
import 'investimenti.dart';
import 'mutui.dart';
import 'stagionalita.dart';
import 'sottoconti.dart';
import 'fondo_emergenza.dart';
import 'rate.dart';
import 'saldi_banca.dart';
import 'spendibile.dart';
import 'condiviso.dart';
import 'cruscotto.dart';
import 'coppia.dart';
import 'etichette.dart';
import 'patrimonio.dart';
import 'piani.dart';
import 'piano_risparmio.dart';
import 'previsione.dart';
import 'promemoria.dart';
import 'scadenze.dart';

part 'archivio_modelli.dart';
part 'archivio_scritture.dart';
part 'archivio_movimenti.dart';
part 'archivio_conti.dart';
part 'archivio_riconcilia.dart';

const _uuid = Uuid();

class Archivio {
  Archivio(this.db, {required this.utenteId});

  final PowerSyncDatabase db;
  final String? Function() utenteId;

  /// Abbonamenti, bollette e altre scadenze.
  late final scadenze = ArchivioScadenze(db, utenteId: utenteId);
  late final piani = ArchivioPiani(this);
  late final consigli = ArchivioConsigli(this);
  late final promemoria = ArchivioPromemoria(this);
  late final avvisi = ArchivioAvvisi(this);
  late final patrimonio = ArchivioPatrimonio(this);
  late final coppia = ArchivioCoppia(this);
  late final previsione = ArchivioPrevisione(this);
  late final saldiBanca = ArchivioSaldiBanca(this);
  late final etichette = ArchivioEtichette(db);
  late final accantonamenti = ArchivioAccantonamenti(this);
  late final amici = ArchivioAmici(this);
  late final garanzie = ArchivioGaranzie(this);
  late final viaggi = ArchivioViaggi(this);
  late final giacenze = ArchivioGiacenze(this);
  late final pianoRisparmio = ArchivioPianoRisparmio(this);
  late final sottoconti = ArchivioSottoconti(this);
  late final interessiDeposito = ArchivioInteressiDeposito(this);
  late final spendibile = ArchivioSpendibile(this);
  late final rate = ArchivioRate(this);
  late final mutui = ArchivioMutui(this);
  late final investimenti = ArchivioInvestimenti(this);
  late final contanti = ArchivioContanti(this);
  late final cambi = ArchivioCambi(this);
  late final stagionalita = ArchivioStagionalita(this);
  late final fondoEmergenza = ArchivioFondoEmergenza(this);
  late final cruscotto = ArchivioCruscotto(db);

  // ---------------------------------------------------------------- sezione

  static const _chiaveSezione = 'sezione';
  var _sezione = Sezione.tutto;
  Future<void>? _sezioneLetta;
  final _cambiSezione = StreamController<Sezione>.broadcast();

  /// Legge la sezione salvata su questo dispositivo (all'avvio, prima di mostrare l'app).
  Future<void> caricaSezione() => _sezioneLetta ??= () async {
    final r = await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiaveSezione]);
    final letta = Sezione.values.asNameMap()[r?['valore']] ?? Sezione.tutto;
    if (letta != _sezione) {
      _sezione = letta;
      _cambiSezione.add(letta);
    }
  }();

  /// La sezione attuale, poi ogni cambio.
  Stream<Sezione> sezione() {
    StreamSubscription<Sezione>? cambi;
    late final StreamController<Sezione> uscita;
    uscita = StreamController<Sezione>(
      onListen: () {
        uscita.add(_sezione);
        cambi = _cambiSezione.stream.listen(uscita.add);
        unawaited(caricaSezione());
      },
      onCancel: () => cambi?.cancel(),
    );
    return uscita.stream;
  }

  /// Sceglie la sezione (resta salvata solo su questo dispositivo).
  Future<void> scegliSezione(Sezione s) async {
    await caricaSezione();
    if (s == _sezione) return;
    _sezione = s;
    _cambiSezione.add(s);
    await db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiaveSezione]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [_chiaveSezione, s.name]);
    });
  }

  /// Ripete [crea] con il tipo di spazio della sezione, ogni volta che cambia.
  /// Parte subito con la sezione gia' nota, senza aspettare il database.
  Stream<T> perSezione<T>(Stream<T> Function(String? tipoSpazio) crea) {
    StreamSubscription<Sezione>? cambi;
    StreamSubscription<T>? interno;
    Sezione? attuale;
    late final StreamController<T> uscita;
    void collega(Sezione s) {
      if (s == attuale) return;
      attuale = s;
      unawaited(interno?.cancel());
      interno = crea(s.tipoSpazio).listen(uscita.add, onError: uscita.addError);
    }

    uscita = StreamController<T>(
      onListen: () {
        collega(_sezione);
        cambi = _cambiSezione.stream.listen(collega);
        unawaited(caricaSezione());
      },
      onCancel: () async {
        await cambi?.cancel();
        await interno?.cancel();
      },
    );
    return uscita.stream;
  }

  /// Condizione SQL sui movimenti della sezione: due parametri, entrambi il tipo di spazio.
  static const _soloSezione = ' AND (? IS NULL OR t.space_id IN (SELECT id FROM spaces WHERE tipo = ?))';

  String get _utente {
    final id = utenteId();
    if (id == null) throw StateError('Nessun utente collegato');
    return id;
  }

  // ---------------------------------------------------------------- letture

  /// Gli spazi dell'utente (personale e di coppia); una lettura sola per tutte le schermate.
  Stream<List<Spazio>> spazi() => _spazi.flusso;
  late final _spazi = FlussoCondiviso(_leggiSpazi);

  Stream<List<Spazio>> _leggiSpazi() => db
      .watch(
        'SELECT id, nome, tipo, owner_id FROM spaces WHERE deleted_at IS NULL '
        "ORDER BY CASE tipo WHEN 'condiviso' THEN 0 ELSE 1 END, nome",
      )
      .map((r) => [for (final x in r) Spazio(x['id'], x['nome'], x['tipo'], x['owner_id'])]);

  static const _sqlConti = '''
    SELECT a.id, a.space_id, a.nome, a.tipo, a.istituto, s.tipo AS tipo_spazio,
           COALESCE(a.saldo_iniziale_cent, 0) + COALESCE((
             SELECT SUM(t.importo_cent) FROM transactions t
             WHERE t.account_id = a.id AND t.stato = 'registrato' AND t.deleted_at IS NULL
               AND t.data >= COALESCE(a.data_saldo_iniziale, '0000-00-00')), 0) AS saldo_cent
    FROM accounts a
    JOIN spaces s ON s.id = a.space_id
    WHERE a.deleted_at IS NULL AND COALESCE(a.archiviato, 0) = 0 AND (? IS NULL OR s.tipo = ?)
    ORDER BY CASE s.tipo WHEN 'condiviso' THEN 0 ELSE 1 END, COALESCE(a.ordine, 0), a.nome
  ''';

  /// Tutti i conti visibili, qualunque sia la sezione (una lettura sola per tutte le schermate).
  Stream<List<Conto>> conti() => _tuttiIConti.flusso;
  late final _tuttiIConti = FlussoCondiviso(() => _conti(null));

  /// I conti della sezione scelta (per il cruscotto).
  Stream<List<Conto>> contiDellaSezione() => _contiDellaSezione.flusso;
  late final _contiDellaSezione = FlussoCondiviso(() => perSezione(_conti));

  Stream<List<Conto>> _conti(String? tipoSpazio) => db
      .watch(_sqlConti, parameters: [tipoSpazio, tipoSpazio])
      .map(
        (r) => [
          for (final x in r)
            Conto(
              id: x['id'],
              spaceId: x['space_id'],
              nome: x['nome'],
              tipo: x['tipo'],
              istituto: x['istituto'],
              saldoCent: x['saldo_cent'] as int,
              spazioCondiviso: x['tipo_spazio'] == 'condiviso',
            ),
        ],
      );

  /// Movimenti della sezione scelta, dal piu' recente.
  Stream<List<VoceMovimento>> movimenti({int limite = 500}) =>
      perSezione((tipo) => _movimenti(limite: limite, tipoSpazio: tipo));

  /// Un movimento (per aprirne la scheda da altre schermate).
  // Prima si scelgono gli ultimi [limite] movimenti (indice sulla data), poi si
  // aggiungono conto, categorie, etichette e scontrini a ciascuno con sottoquery
  // che usano gli indici. Il vecchio LEFT JOIN delle suddivisioni con GROUP BY
  // faceva scorrere a SQLite tutte le suddivisioni per ogni movimento: con dieci
  // anni di movimenti (16.000) l'elenco ci metteva 30 secondi, ora decine di ms.
  Future<VoceMovimento?> movimento(String id) async =>
      (await _movimenti(limite: 1, id: id).first).firstOrNull;

  Stream<List<VoceMovimento>> _movimenti({required int limite, String? tipoSpazio, String? id}) => db
      .watch(
        '''
        SELECT t.id, t.data, COALESCE(t.descrizione, '') AS descrizione, t.importo_cent, t.tipo,
               t.space_id, t.account_id, t.note, t.giroconto_id,
               (t.import_hash IS NULL AND t.import_batch_id IS NULL) AS manuale,
               (t.import_hash LIKE '$prefissoInAttesa%') AS in_attesa,
               a.nome AS conto,
               COALESCE((SELECT group_concat(c.nome, ', ') FROM transaction_splits s
                           JOIN categories c ON c.id = s.category_id
                          WHERE s.transaction_id = t.id AND s.deleted_at IS NULL), '') AS categorie,
               (SELECT MIN(s.category_id) FROM transaction_splits s
                 WHERE s.transaction_id = t.id AND s.deleted_at IS NULL) AS category_id,
               (SELECT COUNT(s.id) FROM transaction_splits s
                 WHERE s.transaction_id = t.id AND s.deleted_at IS NULL) AS numero_split,
               (SELECT group_concat(s.category_id, ',') FROM transaction_splits s
                 WHERE s.transaction_id = t.id AND s.deleted_at IS NULL) AS categorie_id,
               (SELECT group_concat(g.nome, char(31)) FROM transaction_tags tt
                  JOIN tags g ON g.id = tt.tag_id AND g.deleted_at IS NULL
                 WHERE tt.transaction_id = t.id) AS etichette,
               (SELECT COUNT(*) FROM attachments x
                 WHERE x.transaction_id = t.id AND x.deleted_at IS NULL) AS scontrini
        FROM (SELECT * FROM transactions t
              WHERE t.deleted_at IS NULL AND t.stato = 'registrato'$_soloSezione AND (? IS NULL OR t.id = ?)
              ORDER BY t.data DESC, t.created_at DESC
              LIMIT ?) t
        JOIN accounts a ON a.id = t.account_id
        ORDER BY t.data DESC, t.created_at DESC
      ''',
        parameters: [tipoSpazio, tipoSpazio, id, id, limite],
      )
      .map(
        (r) => [
          for (final x in r)
            VoceMovimento(
              id: x['id'],
              data: DateTime.parse(x['data']),
              descrizione: x['descrizione'],
              importoCent: x['importo_cent'] as int,
              tipo: x['tipo'],
              conto: x['conto'],
              categorie: x['categorie'],
              spaceId: x['space_id'],
              accountId: x['account_id'],
              note: x['note'],
              categoryId: x['category_id'],
              numeroSplit: x['numero_split'] as int,
              categoryIds: _elenco(x['categorie_id'], ','),
              etichette: _elenco(x['etichette'], '\x1f')
                ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
              numeroScontrini: x['scontrini'] as int,
              manuale: x['manuale'] == 1,
              girocontoId: x['giroconto_id'] as String?,
              inAttesa: x['in_attesa'] == 1,
            ),
        ],
      );

  /// Categorie di sistema e degli spazi dell'utente, senza quelle nascoste
  /// (una lettura sola per tutte le schermate).
  Stream<AlberoCategorie> categorie() => _categorie.flusso;
  late final _categorie = FlussoCondiviso(_leggiCategorie);

  Stream<AlberoCategorie> _leggiCategorie() => db
      .watch('''
        SELECT id, parent_id, livello, tipo, nome, chiave, icona, colore, space_id
        FROM categories
        WHERE deleted_at IS NULL AND COALESCE(nascosta, 0) = 0
        ORDER BY livello, COALESCE(ordine, 0), nome
      ''')
      .map(
        (r) => AlberoCategorie([
          for (final x in r)
            Categoria(
              id: x['id'],
              parentId: x['parent_id'],
              livello: x['livello'] as int,
              tipo: x['tipo'],
              nome: x['nome'],
              chiave: x['chiave'],
              icona: x['icona'],
              colore: x['colore'],
              spaceId: x['space_id'],
            ),
        ]),
      );

  /// Regole di categorizzazione attive di tutti gli spazi dell'utente.
  Future<List<Regola>> regole() async {
    final r = await db.getAll('SELECT * FROM rules WHERE deleted_at IS NULL AND COALESCE(attiva, 1) = 1');
    return [for (final x in r) ?Regola.daRiga(x)];
  }

  /// Movimenti ancora "da categorizzare" che una regola coprirebbe.
  Future<List<String>> simili(Regola regola) async {
    final segnaposto = List.filled(categorieDaSmistare.length, '?').join(', ');
    final r = await db.getAll(
      '''
      SELECT t.id, t.tipo, t.descrizione, t.note, t.account_id
      FROM transactions t
      JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      WHERE t.deleted_at IS NULL AND t.tipo <> 'giroconto'
      GROUP BY t.id
      HAVING COUNT(s.id) = 1 AND MIN(s.category_id) IN ($segnaposto)
    ''',
      [...categorieDaSmistare],
    );
    return [
      for (final x in r)
        if (regola.corrisponde(
          tipoMovimento: x['tipo'] as String,
          descrizione: (x['descrizione'] as String?) ?? '',
          note: x['note'] as String?,
          accountId: x['account_id'] as String?,
        ))
          x['id'] as String,
    ];
  }

  /// Entrate, spese e soldi messi da parte nel mese (giroconti esclusi, rimborsi
  /// sottratti dalle uscite).
  Stream<TotaliMese> totaliMese(DateTime mese) => _totaliMese.flusso(DateTime(mese.year, mese.month));
  late final _totaliMese = FlussiCondivisi<DateTime, TotaliMese>(_leggiTotaliMese);

  Stream<TotaliMese> _leggiTotaliMese(DateTime mese) {
    final inizio = DateTime(mese.year, mese.month);
    final fine = DateTime(mese.year, mese.month + 1);
    return perSezione(
      (tipo) => db
          .watch(
            '''
      SELECT $sqlTotali
      FROM transactions t
      $sqlUnioneCategorie
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ? AND t.data < ?$_soloSezione
    ''',
            parameters: [_data(inizio), _data(fine), tipo, tipo],
          )
          .map((r) => totaliDaRiga(r.first)),
    );
  }

  /// Spesa netta del mese per categoria (uscite meno rimborsi), in valore assoluto.
  /// Esclude le categorie che non contano come spesa (es. versamenti sul salvadanaio).
  Stream<Map<String?, int>> spesePerCategoria(DateTime mese) =>
      _spesePerCategoria.flusso(DateTime(mese.year, mese.month));
  late final _spesePerCategoria = FlussiCondivisi<DateTime, Map<String?, int>>(_leggiSpesePerCategoria);

  Stream<Map<String?, int>> _leggiSpesePerCategoria(DateTime mese) {
    final inizio = DateTime(mese.year, mese.month);
    final fine = DateTime(mese.year, mese.month + 1);
    return perSezione(
      (tipo) => db
          .watch(
            '''
      SELECT s.category_id, -SUM(COALESCE(s.importo_cent, t.importo_cent)) AS spesa
      FROM transactions t
      $leftJoinSplits
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato'
        AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
        AND COALESCE(c.conta_come_spesa, 1) = 1$_soloSezione
      GROUP BY s.category_id
    ''',
            parameters: [_data(inizio), _data(fine), tipo, tipo],
          )
          .map((r) => {for (final x in r) x['category_id'] as String?: x['spesa'] as int}),
    );
  }

  /// Entrate e uscite degli ultimi [mesi] mesi (mese corrente compreso), dal piu' vecchio.
  Stream<List<(DateTime, TotaliMese)>> andamento({int mesi = 12, DateTime? oggi}) {
    final adesso = oggi ?? DateTime.now();
    final primo = DateTime(adesso.year, adesso.month - mesi + 1);
    return perSezione(
      (tipo) => db
          .watch(
            '''
      SELECT substr(t.data, 1, 7) AS mese, $sqlTotali
      FROM transactions t
      $sqlUnioneCategorie
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.data >= ?$_soloSezione
      GROUP BY mese
    ''',
            parameters: [_data(primo), tipo, tipo],
          )
          .map((r) {
            final perMese = {for (final x in r) x['mese'] as String: totaliDaRiga(x)};
            return [
              for (var i = 0; i < mesi; i++)
                if (DateTime(primo.year, primo.month + i) case final m)
                  (m, perMese[_data(m).substring(0, 7)] ?? TotaliMese(0, 0)),
            ];
          }),
    );
  }

  Future<Set<String>> hashEsistenti(Iterable<String> accountIds, {Set<String> esclusi = const {}}) async {
    final ids = accountIds.toList();
    if (ids.isEmpty) return {};
    final segnaposto = List.filled(ids.length, '?').join(', ');
    final r = await db.getAll(
      'SELECT id, import_hash FROM transactions WHERE import_hash IS NOT NULL '
      'AND deleted_at IS NULL AND account_id IN ($segnaposto)',
      ids,
    );
    return {
      for (final x in r)
        if (!esclusi.contains(x['id'])) x['import_hash'] as String,
    };
  }

}
