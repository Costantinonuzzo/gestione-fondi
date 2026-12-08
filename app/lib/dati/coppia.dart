import 'package:fondi_core/fondi_core.dart';
import 'package:uuid/uuid.dart';

import 'archivio.dart';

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
