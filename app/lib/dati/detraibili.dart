import 'dart:typed_data';

import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';
import 'scontrini.dart';

/// Anno del 730 da preparare: fino a settembre quello passato.
int annoDetraibiliPredefinito(DateTime oggi) => oggi.month <= 9 ? oggi.year - 1 : oggi.year;

/// Spese detraibili di un anno nella sezione scelta.
class DatiDetraibili {
  const DatiDetraibili({
    required this.anno,
    required this.spese,
    required this.scontrini,
    required this.anni,
  });

  final int anno;

  /// Una riga per parte di movimento con una categoria che ha una voce 730.
  final List<SpesaDetraibile> spese;

  /// Scontrini allegati, per movimento.
  final Map<String, List<Scontrino>> scontrini;

  /// Anni con spese detraibili (dal piu' recente), compreso [anno].
  final List<int> anni;

  List<StimaVoce730> get stime {
    final perVoce = <String, int>{};
    for (final s in spese) {
      perVoce.update(s.voce, (v) => v + s.importoCent, ifAbsent: () => s.importoCent);
    }
    return stimaDetrazioni(perVoce);
  }

  int get totaleCent => spese.fold(0, (t, s) => t + s.importoCent);

  int get detrazioneCent => stime.fold(0, (t, s) => t + (s.detrazioneCent ?? 0));

  /// Spese (non rimborsi) senza scontrino allegato.
  List<SpesaDetraibile> get senzaScontrino => [
    for (final s in spese)
      if (s.importoCent > 0 && (scontrini[s.id] ?? const []).isEmpty) s,
  ];
}

/// Un file pronto da salvare, con quanti scontrini contiene.
class FileDetraibili {
  const FileDetraibili({
    required this.nome,
    required this.byte,
    required this.scontrini,
    required this.mancanti,
  });
  final String nome;
  final Uint8List byte;
  final int scontrini;

  /// Scontrini che non si sono potuti scaricare (dispositivo offline).
  final int mancanti;

  bool get zip => nome.endsWith('.zip');
}

String _nomeFile(String testo) =>
    testo.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

extension DetraibiliArchivio on Archivio {
  Stream<DatiDetraibili> detraibili(int anno) => perSezione(
    (tipo) => db
        .watch(
          'SELECT 1',
          triggerOnTables: const {
            'transactions',
            'transaction_splits',
            'categories',
            'attachments',
            'accounts',
          },
        )
        .asyncMap((_) async {
          const filtro = ' AND (? IS NULL OR t.space_id IN (SELECT id FROM spaces WHERE tipo = ?))';
          final righe = await db.getAll(
            '''
            SELECT t.id, t.data, t.descrizione, COALESCE(c.rif_730, p.rif_730) AS voce, c.nome AS categoria,
                   -COALESCE(s.importo_cent, t.importo_cent) AS importo, a.nome AS conto
            FROM transactions t
            JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
            JOIN categories c ON c.id = s.category_id
            LEFT JOIN categories p ON p.id = c.parent_id
            LEFT JOIN accounts a ON a.id = t.account_id
            WHERE t.deleted_at IS NULL AND t.stato = 'registrato'
              AND t.tipo IN ('uscita', 'rimborso') AND t.data >= ? AND t.data < ?
              AND COALESCE(c.rif_730, p.rif_730) IS NOT NULL$filtro
            ORDER BY t.data, t.id
            ''',
            ['$anno-01-01', '${anno + 1}-01-01', tipo, tipo],
          );
          final allegati = await db.getAll(
            '''
            SELECT a.id, a.space_id, a.transaction_id, a.percorso, a.mime, a.dimensione_byte
            FROM attachments a
            JOIN transactions t ON t.id = a.transaction_id
            WHERE a.deleted_at IS NULL AND t.deleted_at IS NULL AND t.data >= ? AND t.data < ?$filtro
            ORDER BY a.created_at, a.id
            ''',
            ['$anno-01-01', '${anno + 1}-01-01', tipo, tipo],
          );
          final anni = await db.getAll(
            '''
            SELECT DISTINCT CAST(substr(t.data, 1, 4) AS INTEGER) AS anno
            FROM transactions t
            JOIN transaction_splits s ON s.transaction_id = t.id AND s.deleted_at IS NULL
            JOIN categories c ON c.id = s.category_id
            LEFT JOIN categories p ON p.id = c.parent_id
            WHERE t.deleted_at IS NULL AND t.stato = 'registrato' AND t.tipo IN ('uscita', 'rimborso')
              AND COALESCE(c.rif_730, p.rif_730) IS NOT NULL$filtro
            ''',
            [tipo, tipo],
          );
          final scontrini = <String, List<Scontrino>>{};
          for (final x in allegati) {
            final s = Scontrino(
              id: x['id'] as String,
              spaceId: x['space_id'] as String,
              transactionId: x['transaction_id'] as String,
              percorso: x['percorso'] as String,
              mime: x['mime'] as String?,
              byte: x['dimensione_byte'] as int?,
            );
            (scontrini[s.transactionId] ??= []).add(s);
          }
          return DatiDetraibili(
            anno: anno,
            spese: [
              for (final x in righe)
                SpesaDetraibile(
                  id: x['id'] as String,
                  data: DateTime.parse(x['data'] as String),
                  voce: x['voce'] as String,
                  categoria: x['categoria'] as String? ?? '',
                  descrizione: x['descrizione'] as String? ?? '',
                  importoCent: x['importo'] as int? ?? 0,
                  conto: x['conto'] as String? ?? '',
                ),
            ],
            scontrini: scontrini,
            anni: {anno, for (final x in anni) x['anno'] as int}.toList()..sort((a, b) => b.compareTo(a)),
          );
        }),
  );

  /// Il file da consegnare al CAF: solo l'Excel, o uno zip con l'Excel e
  /// gli scontrini (con [archivioScontrini] e almeno uno scontrino).
  Future<FileDetraibili> fileDetraibili(
    DatiDetraibili dati, {
    ArchivioScontrini? archivioScontrini,
    List<int> Function(List<int>)? comprimi,
  }) async {
    final base = 'Spese_detraibili_${dati.anno}';
    final file = <String, List<int>>{};
    final usati = <String>{};
    var inclusi = 0, mancanti = 0;
    final spese = <SpesaDetraibile>[];
    final giaFatti = <String, List<String>>{};
    for (final s in dati.spese) {
      final allegati = dati.scontrini[s.id] ?? const <Scontrino>[];
      var nomi = giaFatti[s.id];
      if (nomi == null) {
        nomi = [];
        if (archivioScontrini != null) {
          for (final a in allegati) {
            final f = await archivioScontrini.file(a);
            if (f == null) {
              mancanti++;
              continue;
            }
            final ext = a.percorso.contains('.') ? a.percorso.substring(a.percorso.lastIndexOf('.')) : '';
            final giorno =
                '${s.data.year}-${s.data.month.toString().padLeft(2, '0')}-${s.data.day.toString().padLeft(2, '0')}';
            final testo = _nomeFile(s.descrizione);
            final radice = 'scontrini/$giorno ${testo.length > 40 ? testo.substring(0, 40).trim() : testo}';
            var nome = '$radice$ext';
            for (var i = 2; usati.contains(nome); i++) {
              nome = '$radice ($i)$ext';
            }
            usati.add(nome);
            file[nome] = await f.readAsBytes();
            nomi.add(nome);
            inclusi++;
          }
        }
        giaFatti[s.id] = nomi;
      }
      spese.add(
        SpesaDetraibile(
          id: s.id,
          data: s.data,
          voce: s.voce,
          categoria: s.categoria,
          descrizione: s.descrizione,
          importoCent: s.importoCent,
          conto: s.conto,
          scontrini: nomi,
        ),
      );
    }
    final xlsx = creaDetraibiliXlsx(dati.anno, spese, comprimi: comprimi);
    if (file.isEmpty) {
      return FileDetraibili(nome: '$base.xlsx', byte: xlsx, scontrini: 0, mancanti: mancanti);
    }
    return FileDetraibili(
      nome: '$base.zip',
      byte: creaZip({'$base.xlsx': xlsx, ...file}, comprimi: comprimi),
      scontrini: inclusi,
      mancanti: mancanti,
    );
  }
}
