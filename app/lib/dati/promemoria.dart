import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';

/// Scadenze per i promemoria, impostazioni del dispositivo e avvisi già mostrati.
class ArchivioPromemoria {
  ArchivioPromemoria(this.archivio);

  final Archivio archivio;

  static const _attivi = 'promemoria_attivi';
  static const _ora = 'promemoria_ora';

  Future<String?> _leggi(String chiave) async =>
      (await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [chiave]))?['valore']
          as String?;

  Future<void> _scrivi(String chiave, String valore) => archivio.db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [chiave]);
    await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [chiave, valore]);
  });

  /// Promemoria attivi su questo dispositivo (di default sì).
  Future<bool> attivi() async => await _leggi(_attivi) != '0';
  Future<void> impostaAttivi(bool attivi) => _scrivi(_attivi, attivi ? '1' : '0');

  /// Ora del giorno in cui arrivano gli avvisi (di default le 9).
  Future<int> ora() async => int.tryParse(await _leggi(_ora) ?? '') ?? 9;
  Future<void> impostaOra(int ora) => _scrivi(_ora, '$ora');

  /// Scadenze attive con i pagamenti collegati e i giorni di preavviso.
  Future<List<ScadenzaPromemoria>> scadenze() async {
    final r = await archivio.db.getAll('''
      SELECT r.id, r.nome, r.importo_cent, r.rrule, r.data_inizio, r.data_fine, r.giorni_preavviso,
             (SELECT group_concat(t.data) FROM transactions t
               WHERE t.recurrence_id = r.id AND t.deleted_at IS NULL) AS pagamenti
      FROM recurrences r
      WHERE r.deleted_at IS NULL AND COALESCE(r.attiva, 1) = 1
    ''');
    final out = <ScadenzaPromemoria>[];
    for (final x in r) {
      final Frequenza f;
      try {
        f = Frequenza.daRrule(x['rrule'] as String? ?? '');
      } on FormatException {
        continue;
      }
      final inizio = DateTime.tryParse(x['data_inizio'] as String? ?? '');
      if (inizio == null) continue;
      out.add(
        ScadenzaPromemoria(
          id: x['id'] as String,
          nome: x['nome'] as String? ?? '',
          importoCent: x['importo_cent'] as int? ?? 0,
          frequenza: f,
          inizio: inizio,
          fine: DateTime.tryParse(x['data_fine'] as String? ?? ''),
          pagamenti: [for (final p in ((x['pagamenti'] as String?) ?? '').split(',')) ?DateTime.tryParse(p)],
          giorniPreavviso: leggiPreavviso(x['giorni_preavviso'] as String?),
        ),
      );
    }
    return out;
  }

  /// Chiavi degli avvisi già mostrati (o già affidati al sistema) tra quelle date.
  Future<Set<String>> giaMostrati(Iterable<String> chiavi) async {
    final elenco = chiavi.toList();
    if (elenco.isEmpty) return {};
    final segnaposto = List.filled(elenco.length, '?').join(', ');
    final r = await archivio.db.getAll(
      'SELECT id FROM promemoria_mostrati WHERE id IN ($segnaposto)',
      elenco,
    );
    return {for (final x in r) x['id'] as String};
  }

  Future<void> segnaMostrati(Iterable<String> chiavi) async {
    final elenco = chiavi.toList();
    if (elenco.isEmpty) return;
    final adesso = DateTime.now().toIso8601String();
    await archivio.db.writeTransaction((tx) async {
      for (final k in elenco) {
        await tx.execute('DELETE FROM promemoria_mostrati WHERE id = ?', [k]);
        await tx.execute('INSERT INTO promemoria_mostrati (id, mostrato_il) VALUES (?, ?)', [k, adesso]);
      }
    });
  }

  /// Toglie i segni più vecchi di 90 giorni.
  Future<void> pulisci() => archivio.db.execute('DELETE FROM promemoria_mostrati WHERE mostrato_il < ?', [
    DateTime.now().subtract(const Duration(days: 90)).toIso8601String(),
  ]);
}

/// Legge i giorni di preavviso salvati come JSON ("[7,1]") o array Postgres ("{7,1}").
/// Vuoto o mancante: il preavviso predefinito; "[]" = nessun avviso.
List<int> leggiPreavviso(String? testo) {
  if (testo == null || testo.trim().isEmpty) return preavvisoPredefinito;
  return [for (final m in RegExp(r'-?\d+').allMatches(testo)) int.parse(m.group(0)!)];
}
