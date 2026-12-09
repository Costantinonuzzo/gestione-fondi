import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Un conto con la sua giacenza dell'anno, il bollo e gli interessi ricevuti.
class GiacenzaConto {
  const GiacenzaConto({
    required this.id,
    required this.nome,
    required this.tipo,
    required this.condiviso,
    required this.archiviato,
    required this.giacenza,
    required this.interessiCent,
    required this.saldoOggiCent,
    this.istituto,
    this.tassoLordo,
    this.contoPadreId,
  });

  final String id;
  final String nome;
  final String tipo;
  final String? istituto;

  /// Conto dello spazio di coppia (cointestato).
  final bool condiviso;
  final bool archiviato;
  final GiacenzaAnno giacenza;

  /// Interessi ricevuti nell'anno (entrate di categoria interessi o con "interess").
  final int interessiCent;
  final int saldoOggiCent;

  /// Tasso lordo annuo inserito (in percentuale), se c'e'.
  final double? tassoLordo;

  /// Conto principale di un sottoconto (il conto deposito Revolut del conto
  /// personale): per il bollo conta insieme al conto principale.
  final String? contoPadreId;

  /// Bollo dello 0,20%: solo i conti deposito a se', non i sottoconti di un conto.
  bool get bolloProporzionale => tipiDeposito.contains(tipo) && contoPadreId == null;

  bool get deposito => tipiDeposito.contains(tipo) || tipo == 'salvadanaio';

  /// Tasso effettivo degli interessi ricevuti, riportato a un anno.
  double? get tassoRicevuto => tassoEffettivo(
    interessiCent: interessiCent,
    giacenzaMediaCent: giacenza.giacenzaMediaCent,
    giorni: giacenza.giorniNoti,
  );
}

/// Bollo di un gruppo di conti della stessa banca e intestazione.
class BolloBanca {
  const BolloBanca({
    required this.banca,
    required this.condiviso,
    required this.conti,
    required this.giacenzaMediaCent,
    required this.bolloCent,
    required this.proporzionale,
  });

  final String banca;
  final bool condiviso;
  final List<String> conti;
  final int giacenzaMediaCent;
  final int bolloCent;

  /// 0,20% di un conto deposito invece dei 34,20 € fissi.
  final bool proporzionale;
}

class GiacenzeAnno {
  const GiacenzeAnno({required this.anno, required this.conti, required this.bolli, required this.anni});

  final int anno;
  final List<GiacenzaConto> conti;
  final List<BolloBanca> bolli;

  /// Anni con dati, dal piu' recente.
  final List<int> anni;

  int get bolloCent => bolli.fold(0, (t, b) => t + b.bolloCent);
  int get giacenzaMediaCent => conti.fold(0, (t, c) => t + c.giacenza.giacenzaMediaCent);
  int get saldoFineCent => conti.fold(0, (t, c) => t + (c.giacenza.saldoFineCent ?? 0));
}

/// Giacenza media annua e saldo al 31 dicembre (per l'ISEE), imposta di bollo e
/// interessi dei conti deposito.
class ArchivioGiacenze {
  ArchivioGiacenze(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  static String _chiaveTasso(String contoId) => 'tasso_lordo:$contoId';

  /// Si aggiorna a ogni movimento o conto modificato.
  Stream<GiacenzeAnno> osserva(int anno) => archivio.db
      .watch('SELECT 1', triggerOnTables: const {'accounts', 'transactions', 'impostazioni', 'categories'})
      .asyncMap((_) => calcola(anno));

  Future<GiacenzeAnno> calcola(int anno) async {
    final adesso = oggi();
    final oggiG = DateTime(adesso.year, adesso.month, adesso.day);
    final segnaposto = tipiContoIsee.map((_) => '?').join(', ');
    final righe = await archivio.db.getAll(
      '''
      SELECT a.id, a.nome, a.tipo, a.istituto, s.tipo AS tipo_spazio, COALESCE(a.archiviato, 0) AS archiviato,
             COALESCE(a.saldo_iniziale_cent, 0) AS saldo, a.data_saldo_iniziale, a.conto_padre_id
      FROM accounts a JOIN spaces s ON s.id = a.space_id
      WHERE a.deleted_at IS NULL AND s.deleted_at IS NULL AND a.tipo IN ($segnaposto)
      ORDER BY CASE s.tipo WHEN 'condiviso' THEN 0 ELSE 1 END, COALESCE(a.ordine, 0), a.nome
    ''',
      [...tipiContoIsee],
    );
    final conti = [
      for (final c in righe)
        ContoStorico(
          id: c['id'] as String,
          nome: c['nome'] as String? ?? '',
          tipo: c['tipo'] as String,
          condiviso: c['tipo_spazio'] == 'condiviso',
          saldoInizialeCent: c['saldo'] as int,
          dataSaldoIniziale: DateTime.tryParse('${c['data_saldo_iniziale']}') ?? DateTime(2000),
        ),
    ];
    final primoAnno = conti.isEmpty
        ? oggiG.year
        : conti.map((c) => c.dataSaldoIniziale.year).reduce((a, b) => a < b ? a : b).clamp(2000, oggiG.year);
    final anni = [for (var a = oggiG.year; a >= primoAnno; a--) a];

    final fine = DateTime(anno, 12, 31).isAfter(oggiG) ? oggiG : DateTime(anno, 12, 31);
    final movimenti = await archivio.db.getAll(
      '''
      SELECT t.account_id, t.data, SUM(t.importo_cent) AS importo
      FROM transactions t
      WHERE t.stato = 'registrato' AND t.deleted_at IS NULL AND t.data <= ?
      GROUP BY t.account_id, t.data
    ''',
      [_data(fine)],
    );
    final saldi = AndamentoSaldi.calcola(
      conti: conti,
      movimenti: [
        for (final m in movimenti)
          if (DateTime.tryParse('${m['data']}') case final DateTime g)
            MovimentoGiorno(m['account_id'] as String, g, m['importo'] as int),
      ],
      dal: DateTime(anno),
      al: fine.isBefore(DateTime(anno)) ? DateTime(anno) : fine,
    );
    final saldiOggi = {for (final c in await archivio.conti().first) c.id: c.saldoCent};
    final interessi = {
      for (final r in await archivio.db.getAll(
        '''
        SELECT t.account_id, SUM(COALESCE(s.importo_cent, t.importo_cent)) AS importo
        FROM transactions t
        LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
        LEFT JOIN categories c ON c.id = s.category_id
        WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo = 'entrata'
          AND t.data >= ? AND t.data <= ?
          AND (c.chiave LIKE 'entrata.patrimonio.rendimenti.interessi%'
               OR LOWER(COALESCE(t.descrizione, '')) LIKE '%interess%')
        GROUP BY t.account_id
      ''',
        [_data(DateTime(anno)), _data(fine)],
      ))
        r['account_id'] as String: r['importo'] as int,
    };
    final tassi = {
      for (final r in await archivio.db.getAll(
        "SELECT id, valore FROM impostazioni WHERE id LIKE 'tasso_lordo:%'",
      ))
        (r['id'] as String).substring('tasso_lordo:'.length): double.tryParse('${r['valore']}'),
    };
    final archiviati = {
      for (final c in righe)
        if (c['archiviato'] == 1) c['id'] as String,
    };
    final istituti = {for (final c in righe) c['id'] as String: c['istituto'] as String?};
    final padri = {for (final c in righe) c['id'] as String: c['conto_padre_id'] as String?};

    final elenco = <GiacenzaConto>[];
    for (final c in conti) {
      final g = giacenzaAnno(
        anno: anno,
        giorni: saldi.giorni,
        saldi: saldi.perConto[c.id] ?? const [],
        oggi: oggiG,
      );
      // conti nati dopo l'anno scelto o chiusi da prima: niente da dichiarare
      if (g.giorniNoti == 0) continue;
      elenco.add(
        GiacenzaConto(
          id: c.id,
          nome: c.nome,
          tipo: c.tipo,
          istituto: istituti[c.id],
          condiviso: c.condiviso,
          archiviato: archiviati.contains(c.id),
          giacenza: g,
          interessiCent: interessi[c.id] ?? 0,
          saldoOggiCent: saldiOggi[c.id] ?? (g.saldoFineCent ?? 0),
          tassoLordo: tassi[c.id],
          contoPadreId: padri[c.id],
        ),
      );
    }
    return GiacenzeAnno(anno: anno, conti: elenco, bolli: bolliPerBanca(elenco), anni: anni);
  }

  /// Bollo per banca: i conti correnti e i salvadanai della stessa banca e
  /// intestazione si sommano per la soglia dei 5.000 €; i conti deposito
  /// pagano lo 0,20%. Un sottoconto (il conto deposito Revolut, senza IBAN
  /// suo) conta insieme al suo conto principale, come fa la banca.
  static List<BolloBanca> bolliPerBanca(List<GiacenzaConto> conti) {
    final gruppi = <String, List<GiacenzaConto>>{};
    final out = <BolloBanca>[];
    final perId = {for (final c in conti) c.id: c};
    String chiave(GiacenzaConto c) {
      final banca = (c.istituto ?? '').trim().toLowerCase();
      return '${c.condiviso}|${banca.isEmpty ? c.id : banca}';
    }

    for (final c in conti) {
      final padre = perId[c.contoPadreId];
      if (c.contoPadreId != null) {
        (gruppi[chiave(padre ?? c)] ??= []).add(c);
      } else if (tipiDeposito.contains(c.tipo)) {
        out.add(
          BolloBanca(
            banca: c.istituto ?? c.nome,
            condiviso: c.condiviso,
            conti: [c.nome],
            giacenzaMediaCent: c.giacenza.giacenzaMediaCent,
            bolloCent: bolloDeposito(c.giacenza.giacenzaMediaCent),
            proporzionale: true,
          ),
        );
      } else if (tipiBolloFisso.contains(c.tipo)) {
        (gruppi[chiave(c)] ??= []).add(c);
      }
    }
    for (final g in gruppi.values) {
      final media = g.fold<int>(0, (t, c) => t + c.giacenza.giacenzaMediaCent);
      final primo = g.firstWhere((c) => c.contoPadreId == null, orElse: () => g.first);
      out.add(
        BolloBanca(
          banca: primo.istituto ?? primo.nome,
          condiviso: primo.condiviso,
          conti: [for (final c in g) c.nome],
          giacenzaMediaCent: media,
          bolloCent: bolloContiCorrenti(media),
          proporzionale: false,
        ),
      );
    }
    out.sort((a, b) => b.bolloCent.compareTo(a.bolloCent));
    return out;
  }

  /// Salva (o toglie, con null) il tasso lordo annuo di un conto deposito.
  Future<void> impostaTasso(String contoId, double? tasso) => archivio.db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiaveTasso(contoId)]);
    if (tasso != null) {
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
        _chiaveTasso(contoId),
        '$tasso',
      ]);
    }
  });
}
