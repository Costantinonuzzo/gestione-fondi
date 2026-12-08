import 'dart:async';
import 'dart:convert';

import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';
import 'registro.dart';

const _uuid = Uuid();

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "ANNA BIANCHI" -> "Anna Bianchi".
String nomeLeggibile(String nome) => nome
    .trim()
    .split(RegExp(r'\s+'))
    .where((p) => p.isNotEmpty)
    .map((p) => p[0].toUpperCase() + p.substring(1).toLowerCase())
    .join(' ');

/// Un membro dello spazio di coppia con le sue impostazioni.
class MembroCoppia {
  const MembroCoppia({required this.id, required this.userId, required this.io, this.nomeBanca, this.quota});
  final String id;
  final String userId;
  final bool io;
  final String? nomeBanca;

  /// Percentuale (0-100), se impostata.
  final double? quota;

  String get nome =>
      io ? 'Tu' : (nomeBanca?.trim().isNotEmpty == true ? nomeLeggibile(nomeBanca!) : 'Partner');
}

/// Stato della divisione di coppia per un periodo.
class DatiCoppia {
  const DatiCoppia({
    required this.spaceId,
    required this.membri,
    required this.bilancio,
    required this.nomiBonifici,
  });
  final String spaceId;
  final List<MembroCoppia> membri;
  final BilancioCoppia bilancio;

  /// Nomi che compaiono nelle entrate del conto comune, per suggerire il "nome nei bonifici".
  final List<String> nomiBonifici;

  MembroCoppia? get io => membri.where((m) => m.io).firstOrNull;
  MembroCoppia? get altro => membri.where((m) => !m.io).firstOrNull;
  bool get completa => membri.length == 2;

  String nomeDi(String userId) =>
      membri.where((m) => m.userId == userId).firstOrNull?.nome ?? 'Altra persona';
}

/// Voce di coppia legata a un movimento (per la scheda del movimento).
class VoceDelMovimento {
  const VoceDelMovimento(this.id, this.tipo, this.userId);
  final String id;
  final String tipo;
  final String userId;
}

class ArchivioCoppia {
  ArchivioCoppia(this.archivio);
  final Archivio archivio;

  String get _io => archivio.utenteId() ?? '';

  Future<String?> spazioCondiviso() async {
    final r = await archivio.db.getOptional(
      "SELECT id FROM spaces WHERE tipo = 'condiviso' AND deleted_at IS NULL ORDER BY created_at LIMIT 1",
    );
    return r?['id'] as String?;
  }

  Stream<DatiCoppia?> osserva({DateTime? dal, DateTime? al}) => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'spaces', 'space_members', 'transactions', 'split_entries'})
      .asyncMap((_) => calcola(dal: dal, al: al));

  Future<DatiCoppia?> calcola({DateTime? dal, DateTime? al}) async {
    final spazio = await spazioCondiviso();
    if (spazio == null) return null;
    final io = _io;
    final righeMembri = await archivio.db.getAll(
      "SELECT id, user_id, nome_banca, quota_default FROM space_members WHERE space_id = ? AND ruolo != 'viewer' "
      'ORDER BY CASE WHEN user_id = ? THEN 0 ELSE 1 END, created_at',
      [spazio, io],
    );
    final membri = [
      for (final r in righeMembri)
        MembroCoppia(
          id: r['id'] as String,
          userId: r['user_id'] as String,
          io: r['user_id'] == io,
          nomeBanca: r['nome_banca'] as String?,
          quota: (r['quota_default'] as num?)?.toDouble(),
        ),
    ];
    final movimenti = await archivio.db.getAll(
      '''
      SELECT id, data, importo_cent, tipo, COALESCE(descrizione, '') AS descrizione, COALESCE(note, '') AS note,
             pagato_da
      FROM transactions
      WHERE space_id = ? AND deleted_at IS NULL AND stato = 'registrato'
        -- beni, investimenti e prestiti non sono soldi messi in comune
        AND account_id NOT IN (SELECT id FROM accounts WHERE tipo IN ('investimenti', 'prestito'))
      ''',
      [spazio],
    );
    final voci = await archivio.db.getAll(
      'SELECT id, tipo, user_id, verso_user_id, importo_cent, data, descrizione '
      'FROM split_entries WHERE space_id = ? AND deleted_at IS NULL',
      [spazio],
    );
    final conQuota = membri.where((m) => m.quota != null).toList();
    // una sola quota impostata: l'altra persona ha il resto
    double quotaDi(MembroCoppia m) {
      if (m.quota != null) return m.quota!;
      if (membri.length == 2 && conQuota.length == 1) return 100 - conQuota.single.quota!;
      return 0;
    }

    final bilancio = BilancioCoppia.calcola(
      persone: [
        for (final m in membri)
          PersonaCoppia(id: m.userId, nome: m.nome, quota: quotaDi(m), nomeBanca: m.nomeBanca),
      ],
      movimenti: [
        for (final r in movimenti)
          if (DateTime.tryParse('${r['data']}') case final d?)
            MovimentoComune(
              id: r['id'] as String,
              data: d,
              importoCent: r['importo_cent'] as int,
              tipo: r['tipo'] as String,
              descrizione: '${r['descrizione']} ${r['note']}'.trim(),
              pagatoDa: r['pagato_da'] as String?,
            ),
      ],
      voci: [
        for (final r in voci)
          if (DateTime.tryParse('${r['data']}') case final d?)
            VoceDivisione(
              id: r['id'] as String,
              tipo: r['tipo'] as String,
              userId: r['user_id'] as String,
              versoUserId: r['verso_user_id'] as String?,
              importoCent: r['importo_cent'] as int,
              data: d,
              descrizione: r['descrizione'] as String?,
            ),
      ],
      dal: dal,
      al: al,
    );
    final nomi = <String, int>{};
    for (final r in movimenti) {
      final d = (r['descrizione'] as String).trim();
      if ((r['importo_cent'] as int) > 0 && d.isNotEmpty && !d.contains('&') && r['tipo'] != 'rimborso') {
        nomi[d] = (nomi[d] ?? 0) + 1;
      }
    }
    return DatiCoppia(
      spaceId: spazio,
      membri: membri,
      bilancio: bilancio,
      nomiBonifici: (nomi.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .map((e) => e.key)
          .take(8)
          .toList(),
    );
  }

  /// Reddito medio al mese di chi usa l'app, dai suoi conti personali negli
  /// ultimi 3 mesi interi: stipendi e pensioni, o tutte le entrate se non ci
  /// sono categorie di lavoro. Null se non ci sono entrate. Resta su questo
  /// dispositivo: all'altra persona arriva solo la quota.
  Future<int?> redditoMedioMensile({DateTime? oggi}) async {
    final o = oggi ?? DateTime.now();
    final dal = _data(DateTime(o.year, o.month - 3));
    final al = _data(DateTime(o.year, o.month));
    Future<int> somma(bool soloLavoro) async {
      final r = await archivio.db.get(
        """
        SELECT COALESCE(SUM(COALESCE(s.importo_cent, t.importo_cent)), 0) AS totale
        FROM transactions t
        JOIN spaces sp ON sp.id = t.space_id AND sp.tipo = 'personale' AND sp.deleted_at IS NULL
        LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
        LEFT JOIN categories c ON c.id = s.category_id
        LEFT JOIN categories p ON p.id = c.parent_id
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'entrata'
          AND t.data >= ? AND t.data < ?
          AND (? = 0 OR COALESCE(c.chiave, p.chiave, '') LIKE 'entrata.lavoro%'
                     OR COALESCE(c.chiave, p.chiave, '') LIKE 'entrata.pension%')
        """,
        [dal, al, soloLavoro ? 1 : 0],
      );
      return r['totale'] as int;
    }

    var totale = await somma(true);
    if (totale <= 0) totale = await somma(false);
    return totale <= 0 ? null : (totale / 3).round();
  }

  /// Resoconto del mese di [mese] per lo spazio di coppia (null senza coppia completa).
  Stream<ResocontoCoppia?> osservaResoconto(DateTime mese) => archivio.db
      .watch(
        'SELECT 1',
        triggerOnTables: const {
          'spaces',
          'space_members',
          'transactions',
          'transaction_splits',
          'split_entries',
        },
      )
      .asyncMap((_) => resoconto(mese));

  Future<ResocontoCoppia?> resoconto(DateTime mese) async {
    final inizio = DateTime(mese.year, mese.month);
    final fine = DateTime(mese.year, mese.month + 1, 0);
    final delMese = await calcola(dal: inizio, al: fine);
    if (delMese == null || !delMese.completa) return null;
    final daSempre = await calcola();
    final prima = DateTime(mese.year, mese.month - 1);
    final albero = await archivio.categorie().first;
    final righe = await archivio.db.getAll(
      """
      SELECT t.data, -COALESCE(s.importo_cent, t.importo_cent) AS spesa, s.category_id
      FROM transactions t
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = s.category_id
      WHERE t.space_id = ? AND t.deleted_at IS NULL AND t.stato = 'registrato'
        AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
        AND COALESCE(c.conta_come_spesa, 1) = 1
        AND t.account_id NOT IN (SELECT id FROM accounts WHERE tipo IN ('investimenti', 'prestito'))
      """,
      [delMese.spaceId, _data(prima), _data(DateTime(mese.year, mese.month + 1))],
    );
    final voci = await archivio.db.getAll(
      "SELECT data, tipo, importo_cent FROM split_entries WHERE space_id = ? AND deleted_at IS NULL "
      "AND tipo IN ('spesa_condivisa', 'spesa_personale') AND data >= ? AND data < ?",
      [delMese.spaceId, _data(prima), _data(DateTime(mese.year, mese.month + 1))],
    );
    return resocontoCoppia(
      mese: inizio,
      spese: [
        for (final r in righe)
          if (DateTime.tryParse('${r['data']}') case final d?)
            SpesaComune(d, r['spesa'] as int, switch (r['category_id']) {
              final String id when albero.percorso(id).isNotEmpty => albero.percorso(id).first.nome,
              _ => 'Senza categoria',
            }),
        for (final v in voci)
          if (DateTime.tryParse('${v['data']}') case final d?)
            v['tipo'] == 'spesa_condivisa'
                ? SpesaComune(d, v['importo_cent'] as int, 'Pagate da uno di voi')
                : SpesaComune(d, -(v['importo_cent'] as int), 'Spese personali dal conto comune'),
      ],
      delMese: delMese.bilancio,
      daSempre: daSempre!.bilancio,
    );
  }

  /// Nome nei bonifici e quota (percentuale) di un membro; la quota dell'altro diventa il resto.
  Future<void> impostaMembro(DatiCoppia dati, MembroCoppia membro, {String? nomeBanca, double? quota}) async {
    await archivio.db.writeTransaction((tx) async {
      if (nomeBanca != null) {
        final n = nomeBanca.trim();
        await tx.execute('UPDATE space_members SET nome_banca = ? WHERE id = ?', [
          n.isEmpty ? null : n,
          membro.id,
        ]);
      }
      if (quota != null) {
        final q = quota.clamp(0, 100).toDouble();
        await tx.execute('UPDATE space_members SET quota_default = ? WHERE id = ?', [q, membro.id]);
        for (final altro in dati.membri.where((m) => m.id != membro.id)) {
          if (dati.membri.length == 2) {
            await tx.execute('UPDATE space_members SET quota_default = ? WHERE id = ?', [100 - q, altro.id]);
          }
        }
      }
    });
  }

  /// Chi ha versato un'entrata del conto comune (null per toglierlo).
  Future<void> attribuisci(String transactionId, String? userId) => archivio.db.execute(
    'UPDATE transactions SET pagato_da = ? WHERE id = ? AND pagato_da IS NOT ?',
    [userId, transactionId, userId],
  );

  Future<String> aggiungiVoce({
    required String spaceId,
    required String tipo,
    required String userId,
    required int importoCent,
    required DateTime data,
    String? versoUserId,
    String? descrizione,
    String? transactionId,
  }) async {
    final id = _uuid.v4();
    await archivio.db.execute(
      'INSERT INTO split_entries (id, space_id, tipo, user_id, verso_user_id, importo_cent, data, descrizione, '
      'transaction_id, created_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        spaceId,
        tipo,
        userId,
        versoUserId,
        importoCent.abs(),
        _data(data),
        descrizione,
        transactionId,
        _io,
      ],
    );
    return id;
  }

  Future<void> eliminaVoce(String id) => archivio.db.execute(
    'UPDATE split_entries SET deleted_at = ? WHERE id = ?',
    [DateTime.now().toUtc().toIso8601String(), id],
  );

  /// Per la scheda di un movimento: la coppia (se completa) e se il movimento e' del conto comune.
  Future<({DatiCoppia dati, bool comune})?> contesto(String spaceId) async {
    final dati = await calcola();
    if (dati == null || !dati.completa) return null;
    return (dati: dati, comune: dati.spaceId == spaceId);
  }

  /// Chi ha versato un'entrata (pagato_da), per la scheda del movimento.
  Stream<String?> versatoDa(String transactionId) => archivio.db
      .watch('SELECT pagato_da FROM transactions WHERE id = ?', parameters: [transactionId])
      .map((r) => r.isEmpty ? null : r.first['pagato_da'] as String?);

  // ------------------------------------------------- spese di coppia automatiche

  static const _sqlRegole =
      "SELECT * FROM rules WHERE deleted_at IS NULL AND COALESCE(attiva, 1) = 1 AND azioni LIKE '%\"coppia\"%'";

  /// Regole delle spese di coppia automatiche (di tutti e due).
  Future<List<RegolaCoppia>> regole() async => [
    for (final r in await archivio.db.getAll(_sqlRegole)) ?RegolaCoppia.daRiga(r),
  ];

  Stream<List<RegolaCoppia>> osservaRegole() => archivio.db
      .watch(_sqlRegole, triggerOnTables: const {'rules'})
      .map((r) => [for (final x in r) ?RegolaCoppia.daRiga(x)]);

  /// Salva una regola nello spazio di coppia: dalla prossima sincronizzazione
  /// vale anche per l'altra persona (sui suoi conti personali).
  Future<String> salvaRegola({
    required String spaceId,
    required String nome,
    String? categoryId,
    String? recurrenceId,
    String? testo,
    required DateTime dal,
  }) async {
    final regola = RegolaCoppia(
      id: _uuid.v4(),
      spaceId: spaceId,
      dal: dal,
      categoryId: categoryId,
      recurrenceId: recurrenceId,
      testo: testo,
    );
    await archivio.db.execute(
      'INSERT INTO rules (id, space_id, nome, condizioni, azioni, priorita, attiva, created_at) '
      'VALUES (?, ?, ?, ?, ?, 100, 1, ?)',
      [
        regola.id,
        spaceId,
        nome,
        jsonEncode(regola.condizioni),
        jsonEncode({'coppia': RegolaCoppia.azione}),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    return regola.id;
  }

  /// Toglie la regola; le spese gia' segnate restano.
  Future<void> eliminaRegola(String id) => archivio.db.execute(
    'UPDATE rules SET deleted_at = ?, attiva = 0 WHERE id = ?',
    [DateTime.now().toUtc().toIso8601String(), id],
  );

  /// Segna come spese di coppia le mie spese personali che rientrano in una
  /// regola. Ogni movimento si valuta una volta sola: se la voce viene tolta
  /// a mano non torna. Restituisce quante voci ha aggiunto.
  Future<int> applicaRegole() async {
    final io = archivio.utenteId();
    if (io == null) return 0;
    final spazio = await spazioCondiviso();
    if (spazio == null) return 0;
    final membro = await archivio.db.getOptional(
      'SELECT 1 FROM space_members WHERE space_id = ? AND user_id = ?',
      [spazio, io],
    );
    if (membro == null) return 0;
    final attive = [
      for (final r in await regole())
        if (r.spaceId == spazio) r,
    ];
    if (attive.isEmpty) return 0;
    final dal = attive.map((r) => r.dal).reduce((a, b) => a.isBefore(b) ? a : b);
    final righe = await archivio.db.getAll(
      '''
      SELECT t.id, t.data, t.importo_cent, t.recurrence_id,
             COALESCE(t.descrizione, '') || ' ' || COALESCE(t.note, '') AS descrizione,
             group_concat(s.category_id) AS categorie
      FROM transactions t
      JOIN spaces sp ON sp.id = t.space_id AND sp.tipo = 'personale'
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
      WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'uscita' AND t.importo_cent < 0
        AND t.data >= ?
        AND NOT EXISTS (SELECT 1 FROM split_entries e WHERE e.transaction_id = t.id)
      GROUP BY t.id
      ''',
      [_data(dal)],
    );
    if (righe.isEmpty) return 0;
    final albero = await archivio.categorie().first;
    var aggiunte = 0;
    await archivio.db.writeTransaction((tx) async {
      for (final r in righe) {
        final data = DateTime.tryParse(r['data'] as String? ?? '');
        if (data == null) continue;
        final categorie = <String>{
          for (final c in ((r['categorie'] as String?) ?? '').split(','))
            if (c.isNotEmpty) ...[c, ...albero.percorso(c).map((x) => x.id)],
        };
        final regola = attive
            .where(
              (g) => g.corrisponde(
                data: data,
                categorie: categorie,
                recurrenceId: r['recurrence_id'] as String?,
                descrizione: r['descrizione'] as String,
              ),
            )
            .firstOrNull;
        if (regola == null) continue;
        // stesso id su ogni dispositivo: niente doppioni se due dispositivi la creano insieme
        final id = _uuid.v5(Namespace.url.value, 'gestionefondi:coppia:${r['id']}');
        if (await tx.getOptional('SELECT 1 FROM split_entries WHERE id = ?', [id]) != null) continue;
        await tx.execute(
          'INSERT INTO split_entries (id, space_id, tipo, user_id, importo_cent, data, descrizione, '
          'transaction_id, created_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            id,
            spazio,
            RegolaCoppia.azione,
            io,
            -(r['importo_cent'] as int),
            _data(data),
            (r['descrizione'] as String).trim(),
            r['id'],
            io,
          ],
        );
        aggiunte++;
      }
    });
    return aggiunte;
  }

  /// Voce di coppia gia' collegata a un movimento.
  Stream<VoceDelMovimento?> voceDi(String transactionId) => archivio.db
      .watch(
        'SELECT id, tipo, user_id FROM split_entries WHERE transaction_id = ? AND deleted_at IS NULL LIMIT 1',
        parameters: [transactionId],
      )
      .map(
        (r) => r.isEmpty
            ? null
            : VoceDelMovimento(
                r.first['id'] as String,
                r.first['tipo'] as String,
                r.first['user_id'] as String,
              ),
      );
}

/// Applica le regole delle spese di coppia quando arrivano movimenti nuovi
/// (dalla banca, dagli estratti, a mano) o cambiano categorie e regole.
class DivisioneAutomatica {
  DivisioneAutomatica(this.archivio, {this.attesa = const Duration(seconds: 3)});

  final Archivio archivio;
  final Duration attesa;
  StreamSubscription<void>? _ascolto;
  Timer? _timer;
  Future<int>? _inCorso;

  void avvia() {
    _ascolto ??= archivio.db
        .watch(
          'SELECT 1',
          triggerOnTables: const {'transactions', 'transaction_splits', 'rules', 'space_members'},
        )
        .listen((_) {
          _timer?.cancel();
          _timer = Timer(attesa, () => unawaited(applica()));
        });
  }

  void ferma() {
    _ascolto?.cancel();
    _timer?.cancel();
    _ascolto = null;
  }

  Future<int> applica() => _inCorso ??= () async {
    try {
      return await archivio.coppia.applicaRegole();
    } catch (e, st) {
      Registro.errore('Spese di coppia automatiche non applicate', e, st);
      return 0;
    }
  }().whenComplete(() => _inCorso = null);
}
