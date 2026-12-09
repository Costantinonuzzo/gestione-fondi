import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';
import 'scadenze.dart';
import 'viaggi.dart';

/// Quanto mettere da parte ogni mese per le spese annuali (bollo,
/// assicurazione, TARI) e per quelle previste una volta sola, e il conto di
/// risparmio con cui confrontarlo.
class ArchivioAccantonamenti {
  ArchivioAccantonamenti(this.archivio, {DateTime Function()? oggi}) : oggi = oggi ?? DateTime.now;

  final Archivio archivio;
  final DateTime Function() oggi;

  static const _conto = 'accantonamenti_conto';

  /// Accantonamenti per queste scadenze (le entrate e quelle gia' pagate non contano)
  /// e per i [viaggi] ancora da fare.
  Accantonamenti calcola(Iterable<Scadenza> scadenze, {Iterable<ViaggioPrevisto> viaggi = const []}) =>
      calcolaAccantonamenti([
        for (final v in viaggi) v.daAccantonare,
        for (final s in scadenze)
          if (!s.entrata && s.stato.prossima != null)
            SpesaDaAccantonare(
              id: s.id,
              nome: s.nome,
              importoCent: -s.importoCent,
              frequenza: s.frequenza,
              inizio: s.inizio,
              fine: s.fine,
              prossima: s.stato.prossima,
              creata: s.creata,
            ),
      ], oggi: oggi());

  /// Conto con cui confrontare quanto dovrebbe esserci da parte (null = nessuno).
  Future<String?> conto() async =>
      (await archivio.db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_conto]))?['valore']
          as String?;

  Future<void> scegliConto(String? id) => archivio.db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_conto]);
    if (id != null) await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [_conto, id]);
  });
}
