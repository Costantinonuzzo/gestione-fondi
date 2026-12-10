import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

/// Patrimonio netto e andamento dei saldi dei conti visibili (coppia e personali).
class ArchivioPatrimonio {
  ArchivioPatrimonio(this.archivio);
  final Archivio archivio;

  /// Andamento giorno per giorno da [dal] ad [al] dei conti della sezione scelta;
  /// si aggiorna a ogni modifica.
  Stream<AndamentoSaldi> andamento({required DateTime dal, required DateTime al}) => archivio.perSezione(
    (tipo) => archivio.db
        .watch('SELECT 1', triggerOnTables: const {'accounts', 'transactions', 'spaces'})
        .asyncMap((_) => calcola(dal: dal, al: al, tipoSpazio: tipo)),
  );

  /// Con [tipoSpazio] ('personale' o 'condiviso') solo i conti di quel tipo di spazio;
  /// con [soloLiquidi] senza beni, investimenti e prestiti ([tipiNonLiquidi]);
  /// con [soloSpendibili] anche senza conti deposito e salvadanai ([tipiRisparmio]).
  Future<AndamentoSaldi> calcola({
    required DateTime dal,
    required DateTime al,
    String? tipoSpazio,
    bool soloLiquidi = false,
    bool soloSpendibili = false,
  }) async {
    final conti = await archivio.db.getAll(
      '''
      SELECT a.id, a.nome, a.tipo, s.tipo AS tipo_spazio, COALESCE(a.saldo_iniziale_cent, 0) AS saldo,
             a.data_saldo_iniziale
      FROM accounts a JOIN spaces s ON s.id = a.space_id
      -- come il totale del cruscotto: i conti archiviati non contano
      WHERE a.deleted_at IS NULL AND s.deleted_at IS NULL AND COALESCE(a.archiviato, 0) = 0
        AND (? IS NULL OR s.tipo = ?)${soloLiquidi || soloSpendibili ? " AND a.tipo NOT IN ('investimenti', 'prestito')" : ''}${soloSpendibili ? " AND a.tipo NOT IN ('risparmio', 'salvadanaio')" : ''}
      ORDER BY CASE s.tipo WHEN 'condiviso' THEN 0 ELSE 1 END, COALESCE(a.ordine, 0), a.nome
    ''',
      [tipoSpazio, tipoSpazio],
    );
    final movimenti = await archivio.db.getAll(
      '''
      SELECT t.account_id, t.data, SUM(t.importo_cent) AS importo
      FROM transactions t
      WHERE t.stato = 'registrato' AND t.deleted_at IS NULL AND t.data <= ?
      GROUP BY t.account_id, t.data
    ''',
      [_data(al)],
    );
    return AndamentoSaldi.calcola(
      conti: [
        for (final c in conti)
          ContoStorico(
            id: c['id'] as String,
            nome: c['nome'] as String,
            tipo: c['tipo'] as String,
            condiviso: c['tipo_spazio'] == 'condiviso',
            saldoInizialeCent: c['saldo'] as int,
            dataSaldoIniziale: DateTime.tryParse('${c['data_saldo_iniziale'] ?? ''}') ?? DateTime(2000),
          ),
      ],
      movimenti: [
        for (final m in movimenti)
          if (DateTime.tryParse('${m['data']}') case final g?)
            MovimentoGiorno(m['account_id'] as String, g, m['importo'] as int),
      ],
      dal: dal,
      al: al,
    );
  }
}

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
