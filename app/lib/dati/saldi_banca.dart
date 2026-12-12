import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';
import 'registro.dart';

/// L'ultimo saldo letto dalla banca per un conto collegato, messo a confronto
/// con il saldo dell'app.
class SaldoBancaConto {
  const SaldoBancaConto({
    required this.accountId,
    required this.conto,
    required this.saldoCent,
    required this.tipo,
    required this.inAttesaCent,
    required this.attesoCent,
    required this.appCent,
    required this.allineatoCent,
    required this.al,
  });

  final String accountId;

  /// Nome del conto nell'app.
  final String conto;

  /// Il saldo come lo dice la banca.
  final int saldoCent;

  /// `balance_type` della banca (es. CLBD contabile, ITAV disponibile).
  final String? tipo;

  /// Somma dei movimenti che la banca mostra ma non ha ancora contabilizzato (uscite negative).
  final int inAttesaCent;

  /// Il saldo che l'app deve avere, voci in attesa comprese (come su Revolut).
  final int attesoCent;

  /// Il saldo dell'app.
  final int appCent;

  /// Correzione scritta da sola all'ultima lettura (null se non e' servita).
  final int? allineatoCent;

  /// Quando la banca e' stata letta.
  final DateTime al;

  /// Quanto manca all'app per corrispondere alla banca (negativo se ha di piu').
  int get differenzaCent => attesoCent - appCent;
  bool get corrisponde => differenzaCent == 0;
}

/// Confronto fra il saldo della banca e quello dell'app per i conti collegati:
/// l'ultima lettura si ricorda sul dispositivo (tabella `saldi_banca`).
class ArchivioSaldiBanca {
  ArchivioSaldiBanca(this.archivio);
  final Archivio archivio;

  static const _sql = '''
    SELECT b.id AS account_id, a.nome AS conto, b.saldo_cent, b.tipo, b.in_attesa_cent, b.atteso_cent,
           b.allineato_cent, b.al,
           COALESCE(a.saldo_iniziale_cent, 0) + COALESCE((
             SELECT SUM(t.importo_cent) FROM transactions t
             WHERE t.account_id = a.id AND t.stato = 'registrato' AND t.deleted_at IS NULL
               AND t.data >= COALESCE(a.data_saldo_iniziale, '0000-00-00')), 0) AS app_cent
    FROM saldi_banca b
    JOIN accounts a ON a.id = b.id AND a.deleted_at IS NULL
  ''';

  static SaldoBancaConto _da(Map<String, Object?> x) => SaldoBancaConto(
    accountId: x['account_id'] as String,
    conto: x['conto'] as String? ?? '',
    saldoCent: x['saldo_cent'] as int,
    tipo: x['tipo'] as String?,
    inAttesaCent: (x['in_attesa_cent'] as int?) ?? 0,
    attesoCent: x['atteso_cent'] as int,
    appCent: x['app_cent'] as int,
    allineatoCent: x['allineato_cent'] as int?,
    al: DateTime.tryParse('${x['al'] ?? ''}') ?? DateTime(2000),
  );

  /// Ultima lettura per conto, con il saldo dell'app sempre aggiornato.
  Stream<Map<String, SaldoBancaConto>> tutti() => archivio.db
      .watch(_sql, triggerOnTables: const {'saldi_banca', 'accounts', 'transactions'})
      .map((r) => {for (final x in r) x['account_id'] as String: _da(x)});

  Future<List<SaldoBancaConto>> elenco() async => [for (final x in await archivio.db.getAll(_sql)) _da(x)];

  Future<SaldoBancaConto?> di(String accountId) async {
    final r = await archivio.db.getOptional('$_sql WHERE b.id = ?', [accountId]);
    return r == null ? null : _da(r);
  }

  /// Registra la lettura della banca appena fatta, dopo aver salvato i movimenti
  /// (anche quelli in attesa, che nell'app contano gia' come su Revolut).
  ///
  /// Se il saldo dell'app non corrisponde al disponibile della banca scrive da
  /// se' la correzione "Allineamento al saldo della banca" di oggi (si vede tra
  /// i movimenti). Se non puo' (saldo di partenza dopo oggi) la differenza resta
  /// segnalata e si allinea con un tocco.
  Future<SaldoBancaConto?> registra({
    required String accountId,
    required List<Map<String, dynamic>> saldi,
    required List<MovimentoInAttesa> inAttesa,
    required DateTime oggi,
  }) async {
    final letto = saldoBancaLetto(saldi);
    final atteso = saldoDisponibileBanca(saldi, inAttesa);
    if (letto == null || atteso == null) return null;
    var app = await _saldoApp(accountId);
    int? allineato;
    if (app != atteso) {
      try {
        final id = await archivio.aggiornaValore(
          accountId,
          valoreCent: atteso,
          data: oggi,
          descrizione: descrizioneAllineamentoBanca,
        );
        if (id != null) {
          allineato = atteso - app;
          app = atteso;
        }
      } on ArgumentError catch (e, st) {
        // saldo di partenza dopo oggi: lo segnaliamo e basta
        Registro.errore('Saldo della banca non allineato', e, st);
      }
    }
    await archivio.db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM saldi_banca WHERE id = ?', [accountId]);
      await tx.execute(
        'INSERT INTO saldi_banca (id, saldo_cent, tipo, in_attesa_cent, atteso_cent, allineato_cent, al) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          accountId,
          letto.cent,
          letto.tipo,
          inAttesa.fold<int>(0, (t, m) => t + m.importoCent),
          atteso,
          allineato,
          oggi.toIso8601String(),
        ],
      );
    });
    return di(accountId);
  }

  /// Porta il saldo dell'app a quello della banca all'ultima lettura con una
  /// correzione di oggi. Restituisce la differenza scritta (null se gia' uguale).
  Future<int?> allinea(String accountId, {DateTime? oggi}) async {
    final s = await di(accountId);
    if (s == null || s.corrisponde) return null;
    final id = await archivio.aggiornaValore(
      accountId,
      valoreCent: s.attesoCent,
      data: oggi ?? DateTime.now(),
      descrizione: descrizioneAllineamentoBanca,
    );
    return id == null ? null : s.differenzaCent;
  }

  /// Dimentica la lettura (conto scollegato).
  Future<void> dimentica(String accountId) =>
      archivio.db.execute('DELETE FROM saldi_banca WHERE id = ?', [accountId]);

  Future<int> _saldoApp(String accountId) async {
    final r = await archivio.db.get(
      '''
      SELECT COALESCE(a.saldo_iniziale_cent, 0) + COALESCE((
               SELECT SUM(t.importo_cent) FROM transactions t
               WHERE t.account_id = a.id AND t.stato = 'registrato' AND t.deleted_at IS NULL
                 AND t.data >= COALESCE(a.data_saldo_iniziale, '0000-00-00')), 0) AS saldo
      FROM accounts a WHERE a.id = ?
      ''',
      [accountId],
    );
    return r['saldo'] as int;
  }
}
