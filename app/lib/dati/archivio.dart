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
import 'coppia.dart';
import 'etichette.dart';
import 'patrimonio.dart';
import 'piani.dart';
import 'piano_risparmio.dart';
import 'previsione.dart';
import 'promemoria.dart';
import 'scadenze.dart';

const _uuid = Uuid();

class Spazio {
  Spazio(this.id, this.nome, this.tipo, this.ownerId);
  final String id;
  final String nome;
  final String tipo; // personale | condiviso
  final String? ownerId;
  bool get condiviso => tipo == 'condiviso';
}

/// Cosa mostrano Cruscotto e Movimenti: tutti i conti, solo quelli personali
/// di chi usa l'app (gli altri non arrivano mai sul suo dispositivo) o solo
/// quelli dello spazio di coppia.
enum Sezione {
  tutto(null, 'Tutto'),
  personale('personale', 'Personale'),
  coppia('condiviso', 'Coppia');

  const Sezione(this.tipoSpazio, this.nome);

  /// Tipo di spazio da mostrare (null = tutti).
  final String? tipoSpazio;
  final String nome;
}

class Conto {
  Conto({
    required this.id,
    required this.spaceId,
    required this.nome,
    required this.tipo,
    required this.saldoCent,
    required this.spazioCondiviso,
    this.istituto,
  });
  final String id;
  final String spaceId;
  final String nome;
  final String tipo;
  final String? istituto;
  final int saldoCent;
  final bool spazioCondiviso;
}

/// Descrizione dei movimenti che aggiornano il valore di un bene o di un debito.
const descrizioneAggiornamentoValore = 'Aggiornamento del valore';

/// Giroconto scritto dall'app quando si aggiornano i prezzi dei titoli (investimenti.dart).
const descrizioneAggiornamentoPrezzi = 'Aggiornamento dei prezzi';

/// Giroconto scritto dall'app per allineare un deposito al saldo letto in banca.
const descrizioneAllineamentoBanca = 'Allineamento al saldo della banca';

/// Giroconto scritto dall'app quando si contano i contanti.
const descrizioneConteggioContanti = 'Conteggio dei contanti';

/// Le descrizioni dei giroconti "a una gamba" con cui l'app corregge un saldo: non sono
/// soldi messi da parte, e le somme dei risparmi li saltano (vedi [sqlSenzaCorrezioniSaldo]).
const descrizioniCorrezioneSaldo = [
  descrizioneAggiornamentoValore,
  descrizioneAggiornamentoPrezzi,
  descrizioneAllineamentoBanca,
  descrizioneConteggioContanti,
];

/// Frammento SQL `COALESCE(t.descrizione, '') NOT IN (?, ?, ...)`: tra i parametri vanno
/// passate, nello stesso punto, le [descrizioniCorrezioneSaldo].
String sqlSenzaCorrezioniSaldo([String alias = 't']) =>
    "COALESCE($alias.descrizione, '') NOT IN (${descrizioniCorrezioneSaldo.map((_) => '?').join(', ')})";

class VoceMovimento {
  VoceMovimento({
    required this.id,
    required this.data,
    required this.descrizione,
    required this.importoCent,
    required this.tipo,
    required this.conto,
    required this.categorie,
    this.spaceId = '',
    this.accountId = '',
    this.note,
    this.categoryId,
    this.numeroSplit = 0,
    this.categoryIds = const [],
    this.etichette = const [],
    this.numeroScontrini = 0,
    this.manuale = false,
    this.girocontoId,
    this.inAttesa = false,
  });
  final String id;
  final DateTime data;
  final String descrizione;
  final int importoCent;
  final String tipo;
  final String conto;
  final String categorie;
  final String spaceId;
  final String accountId;
  final String? note;

  /// Categoria (se il movimento ha una sola riga di categoria).
  final String? categoryId;
  final int numeroSplit;

  /// Categorie di tutte le righe del movimento.
  final List<String> categoryIds;

  /// Nomi delle etichette.
  final List<String> etichette;

  /// Foto o PDF di scontrini allegati.
  final int numeroScontrini;

  /// Inserito a mano (non da un estratto o dalla banca): si puo' modificare ed eliminare.
  final bool manuale;

  /// Stesso valore sulle due gambe di un trasferimento tra conti.
  final String? girocontoId;

  /// La banca non l'ha ancora contabilizzato: conta gia' nel saldo, come su
  /// Revolut, e sparisce se il pagamento non va a buon fine.
  final bool inAttesa;

  bool get giroconto => tipo == 'giroconto';
  bool get daCategorizzare => !giroconto && (categoryId == null || categorieDaSmistare.contains(categoryId));
}

/// Categorie assegnate in automatico che l'utente dovrebbe ancora rivedere.
final categorieDaSmistare = {
  idCategoria(CategoriePredefinite.daCategorizzare),
  idCategoria(CategoriePredefinite.entrataVaria),
};

class Categoria {
  Categoria({
    required this.id,
    required this.parentId,
    required this.livello,
    required this.tipo,
    required this.nome,
    this.chiave,
    this.icona,
    this.colore,
    this.spaceId,
  });
  final String id;
  final String? parentId;
  final int livello;
  final String tipo; // spesa | entrata
  final String nome;
  final String? chiave;
  final String? icona;
  final String? colore;
  final String? spaceId;
}

/// Albero delle categorie, con percorso leggibile ("Casa › Utenze › Gas").
class AlberoCategorie {
  AlberoCategorie(List<Categoria> tutte) : perId = {for (final c in tutte) c.id: c} {
    for (final c in tutte) {
      (figli[c.parentId] ??= []).add(c);
    }
  }

  final Map<String, Categoria> perId;
  final Map<String?, List<Categoria>> figli = {};

  List<Categoria> radici(String tipo) => [
    for (final c in figli[null] ?? const <Categoria>[])
      if (c.tipo == tipo) c,
  ];
  List<Categoria> figliDi(String id) => figli[id] ?? const [];

  /// Categorie assegnabili: le foglie (sottocategorie, o categorie senza sottocategorie).
  List<Categoria> foglie(String tipo) => [
    for (final c in perId.values)
      if (c.tipo == tipo && c.livello > 1 && figliDi(c.id).isEmpty) c,
  ];

  List<Categoria> percorso(String id) {
    final r = <Categoria>[];
    var c = perId[id];
    while (c != null) {
      r.insert(0, c);
      c = c.parentId == null ? null : perId[c.parentId];
    }
    return r;
  }

  String nomeCompleto(String id) => percorso(id).map((c) => c.nome).join(' › ');
}

/// Risultato di "applica a tutti i simili".
class EsitoRegola {
  EsitoRegola(this.regola, this.aggiornati);
  final Regola regola;
  final int aggiornati;
}

/// Risultato del salvataggio di un import.
/// Esito della sostituzione dell'estratto conto con i movimenti della banca.
class EsitoSostituzione {
  const EsitoSostituzione({
    required this.tolti,
    required this.abbinati,
    required this.salvataggio,
    required this.saldoAllineato,
  });

  /// Movimenti dell'estratto tolti.
  final int tolti;

  /// Movimenti della banca che hanno preso categoria, etichette e scontrini di quelli tolti.
  final int abbinati;
  final EsitoSalvataggio salvataggio;
  final bool saldoAllineato;
}

/// Dati di un conto da modificare.
class DatiConto {
  const DatiConto({
    required this.nome,
    required this.tipo,
    required this.istituto,
    required this.saldoInizialeCent,
    required this.dataSaldoIniziale,
    required this.archiviato,
    required this.movimenti,
    this.contoPadreId,
  });
  final String nome;
  final String tipo;
  final String? istituto;
  final int saldoInizialeCent;
  final DateTime dataSaldoIniziale;
  final bool archiviato;
  final int movimenti;

  /// Conto principale da cui si riempie (conto deposito, salvadanaio).
  final String? contoPadreId;
}

class EsitoSalvataggio {
  EsitoSalvataggio({
    required this.importati,
    required this.giaPresenti,
    required this.senzaConto,
    required this.saldiImpostati,
    this.categorizzati = 0,
    this.collegatiScadenze = 0,
    this.inAttesa = 0,
    this.confermati = 0,
    this.rientrati = 0,
  });

  /// Movimenti nuovi ancora in attesa alla banca (contano gia' nel saldo).
  final int inAttesa;

  /// Movimenti in attesa che la banca ha contabilizzato.
  final int confermati;

  /// Movimenti in attesa spariti dalla banca senza essere contabilizzati
  /// (pagamento non andato a buon fine): tolti, i soldi rientrano.
  final int rientrati;

  /// Movimenti riconosciuti come pagamenti di una scadenza.
  final int collegatiScadenze;
  final int importati;

  /// Movimenti a cui una regola ha gia' dato la categoria.
  final int categorizzati;
  final int giaPresenti;
  final int senzaConto;

  /// Conti nuovi il cui saldo di partenza e' stato preso dall'estratto.
  final int saldiImpostati;
}

class TotaliMese {
  TotaliMese(this.entrateCent, this.usciteCent, {this.accantonatoCent = 0});
  final int entrateCent;

  /// Spese vere: senza i soldi messi da parte e senza le rettifiche di saldo.
  final int usciteCent;

  /// Versamenti verso risparmi e investimenti (salvadanaio, conto deposito, PAC...):
  /// escono dal conto ma restano tuoi, quindi non sono spese.
  final int accantonatoCent;

  /// Quanto resta delle entrate dopo le spese (comprende i soldi messi da parte).
  int get risparmioCent => entrateCent - usciteCent;
}

/// Somme di entrate, spese vere e soldi messi da parte, divisioni comprese.
/// Le categorie che non contano come spesa (risparmi, investimenti, rettifica
/// del saldo) restano fuori dalle uscite, come nei resoconti Excel e PDF.
/// Va usato con [sqlUnioneCategorie] e l'alias `t` per i movimenti.
const sqlTotali = '''
  COALESCE(SUM(CASE WHEN t.tipo = 'entrata' THEN COALESCE(s.importo_cent, t.importo_cent) ELSE 0 END), 0)
    AS entrate,
  COALESCE(SUM(CASE WHEN t.tipo IN ('uscita', 'rimborso') AND COALESCE(c.conta_come_spesa, 1) = 1
    THEN -COALESCE(s.importo_cent, t.importo_cent) ELSE 0 END), 0) AS uscite,
  COALESCE(SUM(CASE WHEN t.tipo IN ('uscita', 'rimborso') AND COALESCE(c.conta_come_spesa, 1) = 0
    AND COALESCE(c.chiave, '') <> 'spesa.altro.varie.rettifica_saldo'
    THEN -COALESCE(s.importo_cent, t.importo_cent) ELSE 0 END), 0) AS accantonato
''';

/// Le suddivisioni attive del movimento `t`, come `LEFT JOIN transaction_splits s
/// ON s.transaction_id = t.id AND s.deleted_at IS NULL`, ma scritto perche' SQLite
/// usi l'indice: sul lato destro di un LEFT JOIN non riesce a usare l'indice
/// sull'espressione della vista di PowerSync e scorre tutte le suddivisioni per
/// ogni movimento (con dieci anni di dati l'analisi ci metteva due minuti);
/// con la tabella di PowerSync e la stessa espressione dell'indice fa una ricerca
/// puntuale, e il secondo join sull'id da' le colonne con i tipi giusti.
/// Il movimento deve chiamarsi `t`; le colonne della suddivisione sono `s.*`.
const leftJoinSplits = '''
  LEFT JOIN ps_data__transaction_splits sj
    ON CAST(json_extract(sj.data, '\$.transaction_id') AS TEXT) = t.id
   AND json_extract(sj.data, '\$.deleted_at') IS NULL
  LEFT JOIN transaction_splits s ON s.id = sj.id''';

/// Divisioni e categorie dei movimenti, per [sqlTotali].
const sqlUnioneCategorie =
    '''
  $leftJoinSplits
  LEFT JOIN categories c ON c.id = s.category_id
''';

/// [TotaliMese] da una riga con le colonne di [sqlTotali].
TotaliMese totaliDaRiga(Map<String, Object?> r) => TotaliMese(
  r['entrate'] as int? ?? 0,
  r['uscite'] as int? ?? 0,
  accantonatoCent: r['accantonato'] as int? ?? 0,
);

/// Letture e scritture sul database locale. Ogni scrittura finisce nella coda
/// di invio di PowerSync e da li' a Supabase e agli altri dispositivi.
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

  Stream<List<Spazio>> spazi() => db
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

  /// Tutti i conti visibili, qualunque sia la sezione.
  Stream<List<Conto>> conti() => _conti(null);

  /// I conti della sezione scelta (per il cruscotto).
  Stream<List<Conto>> contiDellaSezione() => perSezione(_conti);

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

  /// Categorie di sistema e degli spazi dell'utente, senza quelle nascoste.
  Stream<AlberoCategorie> categorie() => db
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
  Stream<TotaliMese> totaliMese(DateTime mese) {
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
  Stream<Map<String?, int>> spesePerCategoria(DateTime mese) {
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

  // -------------------------------------------------------------- scritture

  /// Crea uno spazio condiviso; sul server il creatore diventa owner.
  Future<String> creaSpazioCondiviso(String nome) async {
    final id = _uuid.v4();
    await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, ?, 'condiviso', ?)", [
      id,
      nome,
      _utente,
    ]);
    return id;
  }

  Future<String> creaConto({
    required String spaceId,
    required String nome,
    required String tipo,
    String? istituto,
    int saldoInizialeCent = 0,
    DateTime? dataSaldoIniziale,
    String? contoPadreId,
  }) async {
    final id = _uuid.v4();
    await db.execute(
      'INSERT INTO accounts (id, space_id, nome, tipo, istituto, saldo_iniziale_cent, '
      'data_saldo_iniziale, conto_padre_id, created_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        spaceId,
        nome,
        tipo,
        istituto,
        saldoInizialeCent,
        _data(dataSaldoIniziale ?? DateTime.now()),
        contoPadreId,
        _utente,
      ],
    );
    return id;
  }

  /// Salva un estratto Revolut nei conti scelti per ogni prodotto.
  /// I movimenti gia' importati vengono saltati. Per un conto ancora senza
  /// movimenti il saldo di partenza viene preso dall'estratto, cosi' il saldo
  /// nell'app coincide con quello della banca.
  /// [formato]: 'revolut_csv' o 'csv_generico' (estratti di altre banche).
  Future<EsitoSalvataggio> importaRevolut({
    required EsitoImportRevolut esito,
    required Map<ProdottoRevolut, String> contoPerProdotto,
    required String nomeFile,
    String formato = 'revolut_csv',
  }) => _importa(
    esito: esito,
    contoPerProdotto: contoPerProdotto,
    nomeFile: nomeFile,
    formato: formato,
    saldoIniziale: (prodotto) => saldoPartenza(esito, prodotto),
  );

  /// Salva nel conto collegato i movimenti letti dalla banca (PSD2), con le
  /// stesse regole, scadenze e controlli dei doppioni dell'estratto conto.
  /// Se il conto e' ancora vuoto, il saldo di partenza fa coincidere il saldo
  /// nell'app con [saldoBancaCent] (il saldo dei soli movimenti contabilizzati).
  ///
  /// [inAttesa]: i movimenti che la banca non ha ancora contabilizzato
  /// ([leggiMovimentiInAttesa]). Come su Revolut contano subito nel saldo;
  /// quando la banca li contabilizza diventano definitivi (con categorie ed
  /// etichette gia' date), se spariscono vengono tolti e i soldi rientrano.
  Future<EsitoSalvataggio> importaDaBanca({
    required EsitoImportRevolut esito,
    required String accountId,
    required String nomeBanca,
    int? saldoBancaCent,
    EsitoImportRevolut? inAttesa,
    DateTime? oggi,
  }) => _importa(
    esito: esito,
    contoPerProdotto: {ProdottoRevolut.corrente: accountId},
    nomeFile: 'Collegamento $nomeBanca',
    formato: 'psd2',
    attese: inAttesa == null ? null : (accountId: accountId, esito: inAttesa),
    saldoIniziale: (_) => saldoBancaCent == null
        ? saldoPartenza(esito, ProdottoRevolut.corrente)
        : saldoPartenzaBanca(esito, saldoBancaCent, oggi: oggi ?? DateTime.now()),
  );

  /// Toglie dal conto i movimenti arrivati dal collegamento con la banca, con le
  /// loro gambe sui Contanti o sui salvadanai e le correzioni "Allineamento al
  /// saldo della banca": serve quando il collegamento ha letto il conto
  /// sbagliato (per esempio quello di un'altra persona). I movimenti scritti a
  /// mano o arrivati da un estratto conto restano. Restituisce quanti ne ha tolti.
  Future<int> togliMovimentiBanca(String accountId) => db.writeTransaction((tx) async {
    final righe = await tx.getAll(
      '''
      SELECT t.id, t.giroconto_id FROM transactions t
      WHERE t.account_id = ? AND t.deleted_at IS NULL AND (
        t.import_batch_id IN (SELECT b.id FROM import_batches b WHERE b.formato = 'psd2')
        OR (t.tipo = 'giroconto' AND t.giroconto_id IS NULL AND t.descrizione = ?))
      ''',
      [accountId, descrizioneAllineamentoBanca],
    );
    final ids = {for (final r in righe) r['id'] as String};
    final tolti = ids.length;
    for (final r in righe) {
      final g = r['giroconto_id'];
      if (g == null) continue;
      final gambe = await tx.getAll(
        'SELECT id FROM transactions WHERE giroconto_id = ? AND deleted_at IS NULL '
        'AND import_hash IS NULL AND import_batch_id IS NULL',
        [g],
      );
      ids.addAll([for (final x in gambe) x['id'] as String]);
    }
    if (ids.isNotEmpty) await _cancellaMovimenti(tx.execute, ids);
    return tolti;
  });

  /// Il conto non si legge piu' dalla banca (scollegato): le voci in attesa
  /// restano come movimenti normali, perche' quasi sempre vengono contabilizzate
  /// e nessuno le toglierebbe piu'. Se il conto si ricollega, la banca le
  /// riconosce dal riferimento e non crea doppioni.
  Future<void> confermaInAttesa(String accountId) => db.execute(
    '''
    UPDATE transactions SET import_hash = substr(import_hash, ${prefissoInAttesa.length + 1})
    WHERE account_id = ? AND deleted_at IS NULL AND import_hash LIKE '$prefissoInAttesa%'
      AND NOT EXISTS (
        SELECT 1 FROM transactions x
        WHERE x.account_id = transactions.account_id AND x.deleted_at IS NULL
          AND x.import_hash = substr(transactions.import_hash, ${prefissoInAttesa.length + 1}))
    ''',
    [accountId],
  );

  /// Movimenti arrivati da un estratto conto (non dalla banca), per conto:
  /// tutti e quelli dal giorno [dal] in poi.
  Stream<Map<String, ({int tutti, int recenti})>> movimentiDaEstratto({required DateTime dal}) => db
      .watch(
        '''
        SELECT t.account_id, COUNT(*) AS tutti, SUM(CASE WHEN t.data >= ? THEN 1 ELSE 0 END) AS recenti
        FROM transactions t JOIN import_batches b ON b.id = t.import_batch_id
        WHERE t.deleted_at IS NULL AND b.formato <> 'psd2'
        GROUP BY t.account_id
        ''',
        parameters: [_giorno(dal)],
      )
      .map(
        (r) => {
          for (final x in r)
            x['account_id'] as String: (tutti: x['tutti'] as int, recenti: (x['recenti'] as int?) ?? 0),
        },
      );

  /// Sostituisce i movimenti dell'estratto conto di un conto collegato con
  /// quelli letti dalla banca ([esito], dal giorno [dal]). Con [tutto] toglie
  /// l'intero estratto, altrimenti solo i movimenti dal giorno [dal], quelli che
  /// la banca puo' fornire. Il movimento della banca uguale a uno tolto (stesso
  /// importo, date vicine) ne prende tipo, categorie, etichette, scontrini,
  /// scadenza e voci di coppia. Infine il saldo dell'app diventa [saldoBancaCent].
  Future<EsitoSostituzione> sostituisciEstratto({
    required String accountId,
    required EsitoImportRevolut esito,
    required String nomeBanca,
    required DateTime dal,
    required bool tutto,
    int? saldoBancaCent,
    EsitoImportRevolut? inAttesa,
    DateTime? oggi,
  }) async {
    final giorno = oggi ?? DateTime.now();
    final vecchi = await db.getAll(
      '''
      SELECT t.id, t.data, t.importo_cent, t.tipo, t.recurrence_id, t.pagato_da, t.note,
             t.giroconto_id, t.rimborso_di
      FROM transactions t JOIN import_batches b ON b.id = t.import_batch_id
      WHERE t.account_id = ? AND t.deleted_at IS NULL AND b.formato <> 'psd2'
        ${tutto ? '' : 'AND t.data >= ?'}
      ORDER BY t.data
      ''',
      [accountId, if (!tutto) _giorno(dal)],
    );
    final togli = {for (final v in vecchi) v['id'] as String};
    final splitVecchi = <String, List<Map<String, Object?>>>{};
    for (final pezzo in _aPezzi(togli.toList())) {
      final righe = await db.getAll(
        'SELECT transaction_id, category_id, importo_cent, note FROM transaction_splits '
        'WHERE deleted_at IS NULL AND transaction_id IN (${List.filled(pezzo.length, '?').join(', ')})',
        pezzo,
      );
      for (final r in righe) {
        (splitVecchi[r['transaction_id'] as String] ??= []).add(r);
      }
    }

    final passaggi = <String, String>{}; // movimento tolto -> movimento della banca
    PianoImport ritocca(PianoImport piano) {
      DateTime data(Object? d) => DateTime.parse(d as String);
      final abbinati = abbinaMovimenti(
        [for (final v in vecchi) (data: data(v['data']), importoCent: v['importo_cent'] as int)],
        [
          for (final n in piano.movimenti)
            (data: data(n.valori['data']), importoCent: n.valori['importo_cent'] as int),
        ],
      );
      final righe = <RigaMovimento>[];
      for (var i = 0; i < piano.movimenti.length; i++) {
        final n = piano.movimenti[i];
        final j = abbinati[i];
        if (j == null) {
          righe.add(n);
          continue;
        }
        final v = vecchi[j];
        final id = n.valori['id'] as String;
        passaggi[v['id'] as String] = id;
        final valori = {...n.valori, 'tipo': v['tipo']};
        for (final c in ['recurrence_id', 'pagato_da', 'giroconto_id', 'rimborso_di']) {
          if (v[c] != null) valori[c] = v[c];
        }
        if (valori['note'] == null && v['note'] != null) valori['note'] = v['note'];
        righe.add(
          RigaMovimento(valori, [
            for (final s in splitVecchi[v['id']] ?? const <Map<String, Object?>>[])
              {
                'id': _uuid.v4(),
                'space_id': n.valori['space_id'],
                'transaction_id': id,
                'category_id': s['category_id'],
                'importo_cent': s['importo_cent'],
                if (s['note'] != null) 'note': s['note'],
              },
          ]),
        );
      }
      return PianoImport(
        piano.batch,
        righe,
        piano.giaPresenti,
        piano.senzaConto,
        categorizzatiDaRegole: piano.categorizzatiDaRegole,
      );
    }

    var saldoAllineato = false;
    final salvataggio = await _importa(
      esito: esito,
      contoPerProdotto: {ProdottoRevolut.corrente: accountId},
      nomeFile: 'Collegamento $nomeBanca',
      formato: 'psd2',
      togli: togli,
      ritocca: ritocca,
      attese: inAttesa == null ? null : (accountId: accountId, esito: inAttesa),
      saldoIniziale: (_) => saldoBancaCent == null
          ? saldoPartenza(esito, ProdottoRevolut.corrente)
          : saldoPartenzaBanca(esito, saldoBancaCent, oggi: giorno),
      dopo: (esegui, leggi, saldoImpostato) async {
        for (final e in passaggi.entries) {
          await esegui(
            'UPDATE attachments SET transaction_id = ? WHERE transaction_id = ? AND deleted_at IS NULL',
            [e.value, e.key],
          );
          await esegui(
            'UPDATE split_entries SET transaction_id = ? WHERE transaction_id = ? AND deleted_at IS NULL',
            [e.value, e.key],
          );
          await esegui(
            'UPDATE transactions SET rimborso_di = ? WHERE rimborso_di = ? AND deleted_at IS NULL',
            [e.value, e.key],
          );
          final etichette = await leggi(
            'SELECT space_id, tag_id FROM transaction_tags WHERE transaction_id = ?',
            [e.key],
          );
          for (final t in etichette) {
            await esegui(
              'INSERT INTO transaction_tags (id, space_id, transaction_id, tag_id) VALUES (?, ?, ?, ?)',
              [_uuid.v4(), t['space_id'], e.value, t['tag_id']],
            );
          }
          await esegui('DELETE FROM transaction_tags WHERE transaction_id = ?', [e.key]);
        }
        if (saldoBancaCent == null || saldoImpostato) return;
        // saldo dell'app = saldo della banca, partendo dal primo movimento rimasto se serve
        final conto = (await leggi(
          'SELECT saldo_iniziale_cent, data_saldo_iniziale FROM accounts WHERE id = ?',
          [accountId],
        )).single;
        final primo =
            (await leggi(
                  'SELECT MIN(data) AS d FROM transactions WHERE account_id = ? AND deleted_at IS NULL',
                  [accountId],
                )).single['d']
                as String?;
        final attuale = conto['data_saldo_iniziale'] as String?;
        final String data;
        if (tutto || attuale == null) {
          data = primo ?? _giorno(giorno);
        } else {
          data = primo != null && primo.compareTo(attuale) < 0 ? primo : attuale;
        }
        // [saldoBancaCent] e' il saldo dei soli contabilizzati: le voci in attesa si aggiungono
        final somma =
            (await leggi(
                  "SELECT COALESCE(SUM(importo_cent), 0) AS s FROM transactions "
                  "WHERE account_id = ? AND deleted_at IS NULL AND stato = 'registrato' AND data >= ? "
                  "AND COALESCE(import_hash, '') NOT LIKE '$prefissoInAttesa%'",
                  [accountId, data],
                )).single['s']
                as int;
        final saldo = saldoBancaCent - somma;
        if (saldo != conto['saldo_iniziale_cent'] || data != attuale) {
          await esegui('UPDATE accounts SET saldo_iniziale_cent = ?, data_saldo_iniziale = ? WHERE id = ?', [
            saldo,
            data,
            accountId,
          ]);
          saldoAllineato = true;
        }
      },
    );
    return EsitoSostituzione(
      tolti: togli.length,
      abbinati: passaggi.length,
      salvataggio: salvataggio,
      saldoAllineato: saldoAllineato || salvataggio.saldiImpostati > 0,
    );
  }

  /// [togli]: movimenti da cancellare nella stessa transazione (non contano come doppioni);
  /// [ritocca]: modifica il piano prima di scriverlo; [dopo]: altre scritture, nella stessa transazione.
  /// [attese]: i movimenti in attesa appena letti dalla banca per quel conto (vedi [importaDaBanca]).
  Future<EsitoSalvataggio> _importa({
    required EsitoImportRevolut esito,
    required Map<ProdottoRevolut, String> contoPerProdotto,
    required String nomeFile,
    required SaldoPartenza? Function(ProdottoRevolut) saldoIniziale,
    String formato = 'revolut_csv',
    Set<String> togli = const {},
    PianoImport Function(PianoImport piano)? ritocca,
    Future<void> Function(_Esegui esegui, _Leggi leggi, bool saldoImpostato)? dopo,
    ({String accountId, EsitoImportRevolut esito})? attese,
  }) async {
    final utente = _utente;
    final riconcilia = attese == null
        ? null
        : await _RiconciliaAttese.leggi(db, attese.accountId, attese.esito, esito);
    final ids = contoPerProdotto.values.toSet().toList();
    final List<Map<String, Object?>> righe = ids.isEmpty
        ? const []
        : await db.getAll('''
            SELECT a.id, a.space_id, s.tipo AS tipo_spazio,
                   (SELECT COUNT(*) FROM transactions t
                     WHERE t.account_id = a.id AND t.deleted_at IS NULL) AS movimenti
            FROM accounts a JOIN spaces s ON s.id = a.space_id
            WHERE a.id IN (${List.filled(ids.length, '?').join(', ')})
          ''', ids);
    final info = {for (final r in righe) r['id'] as String: r};
    final tolti = <String, int>{};
    for (final pezzo in _aPezzi(togli.toList())) {
      final t = await db.getAll(
        'SELECT account_id, COUNT(*) AS n FROM transactions '
        'WHERE deleted_at IS NULL AND id IN (${List.filled(pezzo.length, '?').join(', ')}) GROUP BY account_id',
        pezzo,
      );
      for (final r in t) {
        tolti[r['account_id'] as String] = (tolti[r['account_id']] ?? 0) + (r['n'] as int);
      }
    }

    final destinazioni = <ProdottoRevolut, DestinazioneConto>{
      for (final e in contoPerProdotto.entries)
        if (info[e.value] case final r?)
          e.key: DestinazioneConto(accountId: e.value, spaceId: r['space_id'] as String),
    };
    final piano = pianificaImport(
      esito: riconcilia == null ? esito : riconcilia.conAttese(esito),
      destinazioni: destinazioni,
      hashEsistenti: await hashEsistenti(info.keys, esclusi: togli),
      utenteId: utente,
      nomeFile: nomeFile,
      formato: formato,
      contiPersonali: {
        for (final r in righe)
          if (r['tipo_spazio'] == 'personale') r['id'] as String,
      },
      regole: await regole(),
      contantiPerSpazio: await _contantiPerSpazio(),
      sottoconti: await sottoconti.elenco(),
      regoleSottoconti: await sottoconti.regole(),
    );
    final collegati = await scadenze.collegaImport(piano);
    final confermato = riconcilia == null ? piano : riconcilia.ritocca(piano);
    final daScrivere = ritocca == null ? confermato : ritocca(confermato);

    final saldi = <String, SaldoPartenza>{};
    for (final e in destinazioni.entries) {
      final conto = e.value.accountId;
      final restanti = (info[conto]!['movimenti'] as int) - (tolti[conto] ?? 0);
      if (restanti > 0 || saldi.containsKey(conto)) continue;
      final s = saldoIniziale(e.key);
      if (s != null) saldi[conto] = s;
    }

    await db.writeTransaction((tx) async {
      if (togli.isNotEmpty) await _cancellaMovimenti(tx.execute, togli);
      for (final e in saldi.entries) {
        await tx.execute(
          'UPDATE accounts SET saldo_iniziale_cent = ?, data_saldo_iniziale = ? WHERE id = ?',
          [e.value.saldoCent, e.value.dataTesto, e.key],
        );
      }
      await _scriviPiano(tx.execute, daScrivere);
      if (riconcilia != null) await riconcilia.scrivi(tx.execute, tx.getAll, _cancellaMovimenti);
      if (dopo != null) await dopo(tx.execute, tx.getAll, saldi.isNotEmpty);
    });
    return EsitoSalvataggio(
      // le gambe sul conto Contanti dei prelievi non sono movimenti dell'estratto
      importati: daScrivere.movimenti.where((m) {
        final h = m.valori['import_hash'];
        return h != null && !eInAttesa(h);
      }).length,
      inAttesa: daScrivere.movimenti.where((m) => eInAttesa(m.valori['import_hash'])).length,
      confermati: riconcilia?.confermati ?? 0,
      rientrati: riconcilia?.rientrati ?? 0,
      giaPresenti: piano.giaPresenti - (riconcilia?.giaSalvate ?? 0),
      senzaConto: piano.senzaConto,
      saldiImpostati: saldi.length,
      categorizzati: piano.categorizzatiDaRegole,
      collegatiScadenze: collegati,
    );
  }

  // ------------------------------------------------------ movimenti a mano

  Future<({String spaceId, bool personale})> _infoConto(_Leggi leggi, String accountId) async {
    final r = await leggi(
      'SELECT a.space_id, s.tipo FROM accounts a JOIN spaces s ON s.id = a.space_id WHERE a.id = ?',
      [accountId],
    );
    if (r.isEmpty) throw StateError('Conto non trovato');
    return (spaceId: r.single['space_id'] as String, personale: r.single['tipo'] == 'personale');
  }

  /// Spesa o entrata inserita a mano. [importoCent] e' sempre positivo: il segno
  /// lo decide [entrata]. Senza [categoryId] resta da categorizzare.
  Future<String> creaMovimento({
    required String accountId,
    required bool entrata,
    required int importoCent,
    required DateTime data,
    required String descrizione,
    String? categoryId,
    String? note,
  }) {
    if (importoCent <= 0) throw ArgumentError('Importo non valido');
    final utente = _utente;
    return db.writeTransaction((tx) async {
      final conto = await _infoConto(tx.getAll, accountId);
      final id = _uuid.v4();
      final importo = entrata ? importoCent : -importoCent;
      await _inserisci(tx.execute, 'transactions', {
        'id': id,
        'space_id': conto.spaceId,
        'account_id': accountId,
        'tipo': entrata ? 'entrata' : 'uscita',
        'stato': 'registrato',
        'data': _data(data),
        'importo_cent': importo,
        'valuta': 'EUR',
        'importo_eur_cent': importo,
        'descrizione': descrizione,
        'note': note,
        'pagato_da': conto.personale ? utente : null,
        'created_by': utente,
      });
      await _inserisci(tx.execute, 'transaction_splits', {
        'id': _uuid.v4(),
        'space_id': conto.spaceId,
        'transaction_id': id,
        'category_id':
            categoryId ??
            idCategoria(entrata ? CategoriePredefinite.entrataVaria : CategoriePredefinite.daCategorizzare),
        'importo_cent': importo,
      });
      return id;
    });
  }

  static const _chiaveGuida = 'benvenuto';

  /// La guida al primo avvio e' gia' stata vista (o saltata) su questo dispositivo.
  Future<bool> guidaVista() async =>
      (await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiaveGuida])) != null;

  Future<void> segnaGuidaVista() => db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiaveGuida]);
    await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [_chiaveGuida, 'vista']);
  });

  /// Trasferimento tra due conti (anche di spazi diversi, es. dal personale al
  /// cointestato, o un prelievo verso i contanti): due gambe di giroconto.
  Future<String> creaTrasferimento({
    required String daContoId,
    required String aContoId,
    required int importoCent,
    required DateTime data,
    String? descrizione,
  }) {
    if (importoCent <= 0) throw ArgumentError('Importo non valido');
    if (daContoId == aContoId) throw ArgumentError('Scegli due conti diversi');
    final utente = _utente;
    return db.writeTransaction((tx) async {
      final giroconto = _uuid.v4();
      for (final (conto, importo) in [(daContoId, -importoCent), (aContoId, importoCent)]) {
        final info = await _infoConto(tx.getAll, conto);
        await _inserisci(tx.execute, 'transactions', {
          'id': _uuid.v4(),
          'space_id': info.spaceId,
          'account_id': conto,
          'tipo': 'giroconto',
          'stato': 'registrato',
          'data': _data(data),
          'importo_cent': importo,
          'valuta': 'EUR',
          'importo_eur_cent': importo,
          'descrizione': (descrizione == null || descrizione.trim().isEmpty) ? 'Trasferimento' : descrizione,
          'giroconto_id': giroconto,
          'pagato_da': info.personale ? utente : null,
          'created_by': utente,
        });
      }
      return giroconto;
    });
  }

  /// Un movimento che non e' ne' spesa ne' entrata e non ha un altro conto
  /// dall'altra parte: contanti prestati a qualcuno o tornati indietro.
  /// [importoCent] con segno: negativo esce dal conto, positivo entra.
  Future<String> creaGirocontoSemplice({
    required String accountId,
    required int importoCent,
    required DateTime data,
    required String descrizione,
    String? note,
  }) {
    if (importoCent == 0) throw ArgumentError('Importo non valido');
    final utente = _utente;
    return db.writeTransaction((tx) async {
      final info = await _infoConto(tx.getAll, accountId);
      final id = _uuid.v4();
      await _inserisci(tx.execute, 'transactions', {
        'id': id,
        'space_id': info.spaceId,
        'account_id': accountId,
        'tipo': 'giroconto',
        'stato': 'registrato',
        'data': _data(data),
        'importo_cent': importoCent,
        'valuta': 'EUR',
        'importo_eur_cent': importoCent,
        'descrizione': descrizione,
        'note': (note == null || note.trim().isEmpty) ? null : note.trim(),
        'pagato_da': info.personale ? utente : null,
        'created_by': utente,
      });
      return id;
    });
  }

  /// Mese in cui l'app ha cominciato ad avere movimenti, se e' iniziato a meta'
  /// (banca collegata o estratto importato da quel giorno): racconta solo un
  /// pezzo di mese e nelle medie e nei confronti non conta. Chiave "YYYY-MM",
  /// null se il primo mese e' intero (movimenti dal giorno 1, 2 o 3).
  Future<String?> meseParziale() async {
    final r = await db.get(
      "SELECT MIN(data) AS primo FROM transactions WHERE deleted_at IS NULL AND stato = 'registrato'",
    );
    final primo = DateTime.tryParse('${r['primo'] ?? ''}');
    return primo != null && primo.day > 3 ? _data(primo).substring(0, 7) : null;
  }

  /// Nuovo valore di un bene, un investimento o un prestito: un giroconto
  /// senza controparte con la differenza dal saldo di quel giorno, cosi' non
  /// conta ne' come spesa ne' come entrata. Null se il valore e' gia' quello.
  ///
  /// Per un conto deposito ([interessi]) la differenza in piu' e' un'entrata
  /// "Interessi"; quella in meno, o con [descrizione], resta una correzione.
  Future<String?> aggiornaValore(
    String accountId, {
    required int valoreCent,
    required DateTime data,
    String? descrizione,
    bool interessi = false,
  }) {
    final utente = _utente;
    return db.writeTransaction((tx) async {
      final r = await tx.get(
        """
        SELECT a.data_saldo_iniziale, COALESCE(a.saldo_iniziale_cent, 0) + COALESCE((
          SELECT SUM(t.importo_cent) FROM transactions t
          WHERE t.account_id = a.id AND t.stato = 'registrato' AND t.deleted_at IS NULL
            AND t.data >= COALESCE(a.data_saldo_iniziale, '0000-00-00') AND t.data <= ?), 0) AS saldo
        FROM accounts a WHERE a.id = ?
        """,
        [_data(data), accountId],
      );
      final partenza = DateTime.tryParse('${r['data_saldo_iniziale'] ?? ''}');
      if (partenza != null && data.isBefore(DateTime(partenza.year, partenza.month, partenza.day))) {
        throw ArgumentError('La data è prima del saldo di partenza del conto: cambia il saldo di partenza.');
      }
      final differenza = valoreCent - (r['saldo'] as int);
      if (differenza == 0) return null;
      final info = await _infoConto(tx.getAll, accountId);
      final comeInteressi = interessi && differenza > 0;
      final testo = comeInteressi ? 'Interessi' : (descrizione ?? descrizioneAggiornamentoValore);
      if (!comeInteressi) {
        // due correzioni nello stesso giorno (es. allineamento alla banca prima e dopo
        // aver registrato il movimento che mancava) diventano una sola; se si
        // annullano a vicenda non resta niente
        final stessa = await tx.getOptional(
          "SELECT id, importo_cent FROM transactions WHERE account_id = ? AND data = ? AND tipo = 'giroconto' "
          "AND stato = 'registrato' AND descrizione = ? AND giroconto_id IS NULL AND deleted_at IS NULL",
          [accountId, _data(data), testo],
        );
        if (stessa != null) {
          final id = stessa['id'] as String;
          final somma = (stessa['importo_cent'] as int) + differenza;
          if (somma == 0) {
            await _cancellaMovimenti(tx.execute, {id});
          } else {
            await tx.execute('UPDATE transactions SET importo_cent = ?, importo_eur_cent = ? WHERE id = ?', [
              somma,
              somma,
              id,
            ]);
          }
          return id;
        }
      }
      final id = _uuid.v4();
      await _inserisci(tx.execute, 'transactions', {
        'id': id,
        'space_id': info.spaceId,
        'account_id': accountId,
        'tipo': comeInteressi ? 'entrata' : 'giroconto',
        'stato': 'registrato',
        'data': _data(data),
        'importo_cent': differenza,
        'valuta': 'EUR',
        'importo_eur_cent': differenza,
        'descrizione': testo,
        'pagato_da': info.personale ? utente : null,
        'created_by': utente,
      });
      if (comeInteressi) {
        await _inserisci(tx.execute, 'transaction_splits', {
          'id': _uuid.v4(),
          'space_id': info.spaceId,
          'transaction_id': id,
          'category_id': idCategoria('entrata.patrimonio.rendimenti.interessi_sul_conto'),
          'importo_cent': differenza,
        });
      }
      return id;
    });
  }

  /// Corregge un movimento inserito a mano. Un trasferimento corregge anche l'altra gamba.
  Future<void> modificaMovimento(
    VoceMovimento m, {
    required int importoCent,
    required DateTime data,
    required String descrizione,
    String? note,
  }) {
    if (!m.manuale) throw StateError('Si possono modificare solo i movimenti inseriti a mano');
    if (importoCent <= 0) throw ArgumentError('Importo non valido');
    final importo = m.importoCent < 0 ? -importoCent : importoCent;
    return db.writeTransaction((tx) async {
      await tx.execute(
        'UPDATE transactions SET importo_cent = ?, importo_eur_cent = ?, data = ?, descrizione = ?, note = ? '
        'WHERE id = ?',
        [importo, importo, _data(data), descrizione, note, m.id],
      );
      final righe = await tx.getAll(
        'SELECT id, category_id FROM transaction_splits WHERE transaction_id = ? AND deleted_at IS NULL',
        [m.id],
      );
      if (righe.length == 1) {
        await tx.execute('UPDATE transaction_splits SET importo_cent = ? WHERE id = ?', [
          importo,
          righe.single['id'],
        ]);
      } else if (righe.length > 1) {
        // una divisione su piu' categorie non torna piu' col totale: resta la prima
        await tx.execute(
          'UPDATE transaction_splits SET deleted_at = ? WHERE transaction_id = ? AND deleted_at IS NULL',
          [DateTime.now().toUtc().toIso8601String(), m.id],
        );
        await _assegna(tx.execute, tx.getAll, m.id, m.spaceId, importo, righe.first['category_id'] as String);
      }
      if (m.girocontoId != null) {
        await tx.execute(
          'UPDATE transactions SET importo_cent = ?, importo_eur_cent = ?, data = ?, descrizione = ? '
          'WHERE giroconto_id = ? AND id <> ? AND deleted_at IS NULL',
          [-importo, -importo, _data(data), descrizione, m.girocontoId, m.id],
        );
      }
    });
  }

  /// Elimina un movimento inserito a mano (con l'altra gamba, se e' un trasferimento a mano).
  Future<void> eliminaMovimento(VoceMovimento m) async {
    if (!m.manuale) throw StateError('Si possono eliminare solo i movimenti inseriti a mano');
    final ids = {m.id};
    if (m.girocontoId != null) {
      final altre = await db.getAll(
        'SELECT id FROM transactions WHERE giroconto_id = ? AND deleted_at IS NULL AND '
        'import_hash IS NULL AND import_batch_id IS NULL',
        [m.girocontoId],
      );
      ids.addAll([for (final r in altre) r['id'] as String]);
    }
    await db.writeTransaction((tx) => _cancellaMovimenti(tx.execute, ids));
  }

  /// Divide un movimento su piu' categorie. Gli importi hanno lo stesso segno del
  /// movimento e la loro somma deve essere uguale all'importo.
  Future<void> dividiMovimento(VoceMovimento m, List<({String categoryId, int importoCent})> righe) {
    if (m.giroconto) throw StateError('I trasferimenti non hanno categoria');
    if (righe.isEmpty) throw ArgumentError('Serve almeno una riga');
    final somma = righe.fold<int>(0, (t, r) => t + r.importoCent);
    if (somma != m.importoCent) throw ArgumentError('La somma delle righe non è uguale all\'importo');
    if (righe.any((r) => r.importoCent == 0 || r.importoCent.sign != m.importoCent.sign)) {
      throw ArgumentError('Ogni riga deve avere un importo dello stesso segno del movimento');
    }
    return db.writeTransaction((tx) async {
      await tx.execute(
        'UPDATE transaction_splits SET deleted_at = ? WHERE transaction_id = ? AND deleted_at IS NULL',
        [DateTime.now().toUtc().toIso8601String(), m.id],
      );
      for (final r in righe) {
        await _inserisci(tx.execute, 'transaction_splits', {
          'id': _uuid.v4(),
          'space_id': m.spaceId,
          'transaction_id': m.id,
          'category_id': r.categoryId,
          'importo_cent': r.importoCent,
        });
      }
    });
  }

  /// Righe di categoria di un movimento.
  Future<List<({String categoryId, int importoCent})>> righeDi(String transactionId) async {
    final r = await db.getAll(
      'SELECT category_id, importo_cent FROM transaction_splits '
      'WHERE transaction_id = ? AND deleted_at IS NULL ORDER BY ABS(importo_cent) DESC, id',
      [transactionId],
    );
    return [
      for (final x in r) (categoryId: x['category_id'] as String, importoCent: x['importo_cent'] as int),
    ];
  }

  // ---------------------------------------------------- piu' movimenti insieme

  /// Stessa categoria a piu' movimenti; salta trasferimenti e movimenti divisi.
  /// Restituisce quanti ne ha cambiati.
  Future<int> assegnaCategoriaATutti(Iterable<VoceMovimento> movimenti, String categoryId) =>
      db.writeTransaction((tx) async {
        var n = 0;
        for (final m in movimenti) {
          if (m.giroconto || m.numeroSplit > 1) continue;
          await _assegna(tx.execute, tx.getAll, m.id, m.spaceId, m.importoCent, categoryId);
          n++;
        }
        return n;
      });

  /// Segna (o toglie) come trasferimento interno piu' movimenti. Restituisce quanti ne ha cambiati.
  Future<int> segnaTrasferimentoATutti(
    Iterable<VoceMovimento> movimenti, {
    required bool trasferimento,
  }) async {
    var n = 0;
    for (final m in movimenti) {
      if (m.tipo == 'rimborso' || m.giroconto == trasferimento) continue;
      await segnaTrasferimento(m, trasferimento: trasferimento);
      n++;
    }
    return n;
  }

  // ------------------------------------------------------------------ conti

  /// Conti archiviati (non contano nei totali), per riprenderli.
  Stream<List<Conto>> contiArchiviati() => db
      .watch(
        'SELECT a.id, a.space_id, a.nome, a.tipo, a.istituto, s.tipo AS tipo_spazio '
        'FROM accounts a JOIN spaces s ON s.id = a.space_id '
        'WHERE a.deleted_at IS NULL AND COALESCE(a.archiviato, 0) = 1 ORDER BY a.nome',
      )
      .map(
        (r) => [
          for (final x in r)
            Conto(
              id: x['id'],
              spaceId: x['space_id'],
              nome: x['nome'],
              tipo: x['tipo'],
              istituto: x['istituto'],
              saldoCent: 0,
              spazioCondiviso: x['tipo_spazio'] == 'condiviso',
            ),
        ],
      );

  /// Dati modificabili di un conto.
  Future<DatiConto> datiConto(String id) async {
    final r = await db.get(
      'SELECT nome, tipo, istituto, COALESCE(saldo_iniziale_cent, 0) AS saldo, data_saldo_iniziale, '
      'COALESCE(archiviato, 0) AS archiviato, conto_padre_id, '
      '(SELECT COUNT(*) FROM transactions t WHERE t.account_id = accounts.id AND t.deleted_at IS NULL) '
      'AS movimenti FROM accounts WHERE id = ?',
      [id],
    );
    return DatiConto(
      nome: r['nome'] as String,
      tipo: r['tipo'] as String,
      istituto: r['istituto'] as String?,
      saldoInizialeCent: r['saldo'] as int,
      dataSaldoIniziale: DateTime.tryParse('${r['data_saldo_iniziale']}') ?? DateTime.now(),
      archiviato: r['archiviato'] == 1,
      movimenti: r['movimenti'] as int,
      contoPadreId: r['conto_padre_id'] as String?,
    );
  }

  Future<void> modificaConto(
    String id, {
    required String nome,
    required String tipo,
    String? istituto,
    required int saldoInizialeCent,
    required DateTime dataSaldoIniziale,
    String? contoPadreId,
  }) => db.execute(
    'UPDATE accounts SET nome = ?, tipo = ?, istituto = ?, saldo_iniziale_cent = ?, data_saldo_iniziale = ?, '
    'conto_padre_id = ? WHERE id = ?',
    [nome, tipo, istituto, saldoInizialeCent, _data(dataSaldoIniziale), _padre(id, contoPadreId), id],
  );

  /// Un conto non puo' essere il conto principale di se stesso.
  static String? _padre(String id, String? contoPadreId) => contoPadreId == id ? null : contoPadreId;

  Future<void> archiviaConto(String id, {required bool archiviato}) =>
      db.execute('UPDATE accounts SET archiviato = ? WHERE id = ?', [archiviato ? 1 : 0, id]);

  /// Elimina un conto senza movimenti (quelli con movimenti si archiviano).
  Future<void> eliminaConto(String id) => db.writeTransaction((tx) async {
    final n = await tx.getAll(
      'SELECT COUNT(*) AS n FROM transactions WHERE account_id = ? AND deleted_at IS NULL',
      [id],
    );
    if ((n.single['n'] as int) > 0) {
      throw StateError('Il conto ha dei movimenti: archivialo per toglierlo dai totali');
    }
    await tx.execute('UPDATE accounts SET deleted_at = ? WHERE id = ?', [
      DateTime.now().toUtc().toIso8601String(),
      id,
    ]);
  });

  /// Sposta un conto di un posto in su ([su]) o in giu' tra i conti del suo spazio.
  Future<void> spostaConto(String id, {required bool su}) => db.writeTransaction((tx) async {
    final spazio = (await tx.getAll('SELECT space_id FROM accounts WHERE id = ?', [id])).single['space_id'];
    final conti = [
      for (final r in await tx.getAll(
        'SELECT id FROM accounts WHERE space_id = ? AND deleted_at IS NULL AND COALESCE(archiviato, 0) = 0 '
        'ORDER BY COALESCE(ordine, 0), nome',
        [spazio],
      ))
        r['id'] as String,
    ];
    final i = conti.indexOf(id);
    final j = su ? i - 1 : i + 1;
    if (i < 0 || j < 0 || j >= conti.length) return;
    conti[i] = conti[j];
    conti[j] = id;
    for (final (k, conto) in conti.indexed) {
      await tx.execute('UPDATE accounts SET ordine = ? WHERE id = ? AND COALESCE(ordine, -1) <> ?', [
        k,
        conto,
        k,
      ]);
    }
  });

  /// Il conto Contanti (il primo, se sono piu') di ogni spazio, per i prelievi al bancomat.
  Future<Map<String, String>> _contantiPerSpazio() async {
    final r = await db.getAll(
      "SELECT id, space_id FROM accounts WHERE tipo = 'contanti' AND deleted_at IS NULL "
      'AND COALESCE(archiviato, 0) = 0 ORDER BY COALESCE(ordine, 0), created_at DESC',
    );
    final mappa = <String, String>{};
    for (final x in r) {
      mappa.putIfAbsent(x['space_id'] as String, () => x['id'] as String);
    }
    return mappa;
  }

  /// Segna un movimento come trasferimento interno (giroconto: denaro spostato tra
  /// conti propri o in contanti), senza categoria e fuori dai totali di spese ed
  /// entrate. Con [trasferimento] false torna uscita o entrata secondo il segno,
  /// da categorizzare.
  Future<void> segnaTrasferimento(VoceMovimento m, {required bool trasferimento}) async {
    final scollega = trasferimento ? null : await sottoconti.scollegamento(m);
    return db.writeTransaction((tx) async {
      final adesso = DateTime.now().toUtc().toIso8601String();
      await tx.execute(
        'UPDATE transaction_splits SET deleted_at = ? WHERE transaction_id = ? AND deleted_at IS NULL',
        [adesso, m.id],
      );
      if (trasferimento) {
        await tx.execute("UPDATE transactions SET tipo = 'giroconto' WHERE id = ?", [m.id]);
        return;
      }
      // un trasferimento col conto deposito: sparisce anche la sua gamba nel deposito
      await scollega?.call(tx.execute);
      final entrata = m.importoCent > 0;
      await tx.execute('UPDATE transactions SET tipo = ?, giroconto_id = NULL WHERE id = ?', [
        entrata ? 'entrata' : 'uscita',
        m.id,
      ]);
      await tx.execute(
        'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) VALUES (?, ?, ?, ?, ?)',
        [
          _uuid.v4(),
          m.spaceId,
          m.id,
          idCategoria(entrata ? CategoriePredefinite.entrataVaria : CategoriePredefinite.daCategorizzare),
          m.importoCent,
        ],
      );
    });
  }

  /// Assegna una categoria a un movimento con una sola riga di categoria
  /// (o senza: in quel caso la crea).
  Future<void> assegnaCategoria(VoceMovimento m, String categoryId) async {
    await db.writeTransaction(
      (tx) => _assegna(tx.execute, tx.getAll, m.id, m.spaceId, m.importoCent, categoryId),
    );
  }

  Future<void> _assegna(
    _Esegui esegui,
    _Leggi leggi,
    String transactionId,
    String spaceId,
    int importoCent,
    String categoryId,
  ) async {
    final split = await leggi(
      'SELECT id FROM transaction_splits WHERE transaction_id = ? AND deleted_at IS NULL',
      [transactionId],
    );
    if (split.length > 1) {
      throw StateError('Il movimento è diviso su più categorie: modifica le singole righe.');
    }
    if (split.isEmpty) {
      await esegui(
        'INSERT INTO transaction_splits (id, space_id, transaction_id, category_id, importo_cent) VALUES (?, ?, ?, ?, ?)',
        [_uuid.v4(), spaceId, transactionId, categoryId, importoCent],
      );
    } else {
      await esegui('UPDATE transaction_splits SET category_id = ? WHERE id = ? AND category_id IS NOT ?', [
        categoryId,
        split.single['id'],
        categoryId,
      ]);
    }
  }

  /// Salva una regola e la applica ai movimenti ancora da categorizzare.
  Future<EsitoRegola> creaRegolaEApplica({
    required String spaceId,
    required String testo,
    required String categoryId,
    required String tipoCategoria,
    String? nome,
  }) async {
    final regola = Regola(
      id: _uuid.v4(),
      spaceId: spaceId,
      nome: nome ?? testo.trim(),
      testi: [testo],
      verso: VersoRegola.perTipoCategoria(tipoCategoria),
      categoryId: categoryId,
    );
    if (regola.testi.isEmpty) throw ArgumentError('Testo della regola vuoto');
    final ids = await simili(regola);
    await db.writeTransaction((tx) async {
      await _inserisci(tx.execute, 'rules', regola.comeRiga());
      for (final id in ids) {
        await tx.execute(
          'UPDATE transaction_splits SET category_id = ? WHERE transaction_id = ? AND deleted_at IS NULL',
          [categoryId, id],
        );
      }
    });
    return EsitoRegola(regola, ids.length);
  }

  /// Scrive un import in un'unica transazione locale (batch, movimenti, split).
  Future<void> salvaImport(PianoImport piano) => db.writeTransaction((tx) => _scriviPiano(tx.execute, piano));

  Future<void> _scriviPiano(_Esegui esegui, PianoImport piano) async {
    for (final b in piano.batch) {
      await _inserisci(esegui, 'import_batches', b);
    }
    for (final m in piano.movimenti) {
      await _inserisci(esegui, 'transactions', m.valori);
      for (final s in m.split) {
        await _inserisci(esegui, 'transaction_splits', s);
      }
    }
  }

  /// Cancella (in modo logico) dei movimenti con le loro righe di categoria.
  Future<void> _cancellaMovimenti(_Esegui esegui, Set<String> ids) async {
    final adesso = DateTime.now().toUtc().toIso8601String();
    for (final pezzo in _aPezzi(ids.toList())) {
      final segnaposto = List.filled(pezzo.length, '?').join(', ');
      await esegui(
        'UPDATE transactions SET deleted_at = ? WHERE deleted_at IS NULL AND id IN ($segnaposto)',
        [adesso, ...pezzo],
      );
      await esegui(
        'UPDATE transaction_splits SET deleted_at = ? WHERE deleted_at IS NULL AND transaction_id IN ($segnaposto)',
        [adesso, ...pezzo],
      );
    }
  }

  Future<void> _inserisci(_Esegui esegui, String tabella, Map<String, Object?> valori) {
    final colonne = valori.keys.toList();
    final segnaposto = List.filled(colonne.length, '?').join(', ');
    return esegui('INSERT INTO $tabella (${colonne.join(', ')}) VALUES ($segnaposto)', [
      for (final c in colonne) valori[c],
    ]);
  }
}

/// `execute` di una transazione di scrittura.
typedef _Esegui = Future<Object?> Function(String sql, [List<Object?> parametri]);

/// Allinea i movimenti in attesa di un conto collegato a quello che dice la
/// banca, come fa Revolut: le voci nuove si salvano e contano subito nel saldo,
/// quelle contabilizzate diventano definitive (stesso movimento, con categorie,
/// etichette e scontrini gia' dati), quelle sparite senza essere contabilizzate
/// (pagamento non andato a buon fine) vengono tolte e i soldi rientrano.
class _RiconciliaAttese {
  _RiconciliaAttese._(this._esistenti, this._attese, this._correnti);

  /// Movimenti in attesa gia' salvati nel conto.
  final List<Map<String, Object?>> _esistenti;

  /// Movimenti in attesa appena letti dalla banca.
  final List<MovimentoProposto> _attese;

  /// Impronte delle voci che la banca mostra ancora in attesa.
  final Set<String> _correnti;

  /// Movimento in attesa -> valori del movimento contabilizzato che lo conferma.
  final _conferme = <String, Map<String, Object?>>{};
  int confermati = 0;
  int rientrati = 0;

  static Future<_RiconciliaAttese> leggi(
    PowerSyncDatabase db,
    String accountId,
    EsitoImportRevolut attese,
    EsitoImportRevolut contabilizzati,
  ) async {
    final esistenti = await db.getAll(
      "SELECT id, data, importo_cent, import_hash, COALESCE(descrizione, '') AS descrizione, giroconto_id "
      "FROM transactions WHERE account_id = ? AND deleted_at IS NULL AND import_hash LIKE '$prefissoInAttesa%'",
      [accountId],
    );
    // alcune banche mostrano per un po' la stessa voce sia in attesa sia contabilizzata: vale la seconda
    final contabili = {for (final m in contabilizzati.movimenti) m.importHash};
    final ancora = [
      for (final m in attese.movimenti)
        if (!contabili.contains(hashContabilizzato(m.importHash))) m,
    ];
    return _RiconciliaAttese._(
      [for (final r in esistenti) Map<String, Object?>.of(r)],
      ancora,
      {for (final m in ancora) m.importHash},
    );
  }

  /// Le voci in attesa gia' salvate e ancora in attesa: il piano le salta come doppioni.
  int get giaSalvate {
    final salvate = {for (final r in _esistenti) r['import_hash']};
    return _attese.where((m) => salvate.contains(m.importHash)).length;
  }

  /// I movimenti da pianificare: i contabilizzati e quelli in attesa.
  EsitoImportRevolut conAttese(EsitoImportRevolut esito) =>
      EsitoImportRevolut([...esito.movimenti, ..._attese], esito.scartate, esito.righeLette);

  List<Map<String, Object?>> get _spariti => [
    for (final r in _esistenti)
      if (!_correnti.contains(r['import_hash'])) r,
  ];

  /// Toglie dal piano i movimenti contabilizzati che confermano una voce in attesa.
  PianoImport ritocca(PianoImport piano) {
    final spariti = _spariti;
    if (spariti.isEmpty) return piano;
    final contabilizzati = [
      for (var i = 0; i < piano.movimenti.length; i++)
        if (piano.movimenti[i].valori['import_hash'] case final String h when !eInAttesa(h)) i,
    ];
    MovimentoInAttesaDaAbbinare voce(Map<String, Object?> v) => (
      hash: v['import_hash'] as String,
      data: DateTime.parse(v['data'] as String),
      importoCent: v['importo_cent'] as int,
      descrizione: (v['descrizione'] as String?) ?? '',
    );
    final abbinati = abbinaInAttesa(
      [for (final r in spariti) voce(r)],
      [for (final i in contabilizzati) voce(piano.movimenti[i].valori)],
    );
    if (abbinati.isEmpty) return piano;
    final togli = <String>{};
    final gambe = <String>{};
    for (final e in abbinati.entries) {
      final valori = piano.movimenti[contabilizzati[e.key]].valori;
      _conferme[spariti[e.value]['id'] as String] = valori;
      togli.add(valori['id'] as String);
      if (valori['giroconto_id'] case final String g) gambe.add(g);
    }
    final righe = [
      for (final m in piano.movimenti)
        if (!togli.contains(m.valori['id']) &&
            !(m.valori['import_hash'] == null && gambe.contains(m.valori['giroconto_id'])))
          m,
    ];
    final perBatch = <Object?, int>{};
    for (final m in righe) {
      final b = m.valori['import_batch_id'];
      if (b != null) perBatch[b] = (perBatch[b] ?? 0) + 1;
    }
    return PianoImport(
      [
        for (final b in piano.batch)
          if (perBatch[b['id']] case final n?) {...b, 'importati': n},
      ],
      righe,
      piano.giaPresenti,
      piano.senzaConto,
      categorizzatiDaRegole: piano.categorizzatiDaRegole,
    );
  }

  /// Scrive conferme, cambi d'importo delle voci ancora in attesa e voci rientrate.
  Future<void> scrivi(
    _Esegui esegui,
    _Leggi leggi,
    Future<void> Function(_Esegui esegui, Set<String> ids) cancella,
  ) async {
    Future<void> aggiorna(
      Map<String, Object?> r, {
      required String data,
      required int cent,
      String? hash,
    }) async {
      final id = r['id'] as String;
      await esegui(
        'UPDATE transactions SET data = ?, importo_cent = ?, importo_eur_cent = ?, import_hash = ? WHERE id = ?',
        [data, cent, cent, hash ?? r['import_hash'], id],
      );
      if (cent != r['importo_cent']) {
        // una sola riga di categoria segue l'importo; se il movimento e' diviso resta com'e'
        await esegui(
          'UPDATE transaction_splits SET importo_cent = ? WHERE transaction_id = ? AND deleted_at IS NULL '
          'AND (SELECT COUNT(*) FROM transaction_splits x WHERE x.transaction_id = ? AND x.deleted_at IS NULL) = 1',
          [cent, id, id],
        );
      }
      if (r['giroconto_id'] case final String g) {
        await esegui(
          'UPDATE transactions SET data = ?, importo_cent = ?, importo_eur_cent = ? '
          'WHERE giroconto_id = ? AND id <> ? AND import_hash IS NULL AND deleted_at IS NULL',
          [data, -cent, -cent, g, id],
        );
      }
    }

    final perHash = {for (final r in _esistenti) r['import_hash'] as String: r};
    for (final m in _attese) {
      final r = perHash[m.importHash];
      if (r == null) continue;
      final data = _giorno(m.data);
      if (r['importo_cent'] != m.importoCent || r['data'] != data) {
        await aggiorna(r, data: data, cent: m.importoCent);
      }
    }
    final via = <String>{};
    final gambe = <String>{};
    for (final r in _spariti) {
      final conferma = _conferme[r['id']];
      if (conferma != null) {
        await aggiorna(
          r,
          data: conferma['data'] as String,
          cent: conferma['importo_cent'] as int,
          hash: conferma['import_hash'] as String,
        );
        confermati++;
      } else {
        via.add(r['id'] as String);
        if (r['giroconto_id'] case final String g) gambe.add(g);
      }
    }
    if (via.isEmpty) return;
    rientrati = via.length;
    for (final g in gambe) {
      final altre = await leggi(
        'SELECT id FROM transactions WHERE giroconto_id = ? AND import_hash IS NULL AND deleted_at IS NULL',
        [g],
      );
      via.addAll([for (final a in altre) a['id'] as String]);
    }
    await cancella(esegui, via);
  }
}

/// `getAll` di una transazione.
typedef _Leggi = Future<List<Map<String, Object?>>> Function(String sql, [List<Object?> parametri]);

List<String> _elenco(Object? testo, String separatore) =>
    testo is String && testo.isNotEmpty ? testo.split(separatore) : <String>[];

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Elenchi lunghi divisi in pezzi, per non superare i parametri di una query.
Iterable<List<T>> _aPezzi<T>(List<T> elenco, [int dimensione = 400]) sync* {
  for (var i = 0; i < elenco.length; i += dimensione) {
    yield elenco.sublist(i, i + dimensione > elenco.length ? elenco.length : i + dimensione);
  }
}

String _giorno(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
