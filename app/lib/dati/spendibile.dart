import 'package:fondi_core/fondi_core.dart';

import 'archivio.dart';
import 'piano_risparmio.dart';
import 'previsione.dart';

/// "Quanto posso spendere": lo spendibile di tutti i conti di tutti i giorni,
/// dalla previsione di fine mese e da quanto manca al piano di risparmio.
class ArchivioSpendibile {
  ArchivioSpendibile(this.archivio, {DateTime Function()? orologio}) : _adesso = orologio ?? DateTime.now;
  final Archivio archivio;
  final DateTime Function() _adesso;

  /// Si aggiorna con movimenti, conti, scadenze, viaggi, obiettivi e piano.
  Stream<Spendibile?> osserva() => archivio.db
      .watch(
        'SELECT 1',
        triggerOnTables: const {
          'accounts',
          'transactions',
          'transaction_splits',
          'recurrences',
          'spaces',
          'trips',
          'transaction_tags',
          'goals',
          'goal_contributions',
          'impostazioni',
          'categories',
        },
      )
      .asyncMap((_) => calcola());

  /// Null senza conti. Il piano conta solo se ha dati a sufficienza.
  Future<Spendibile?> calcola() async {
    final previsioni = await ArchivioPrevisione(archivio, orologio: _adesso).calcola();
    if (previsioni.isEmpty) return null;
    final piani = await ArchivioPianoRisparmio(archivio, oggi: _adesso).calcola();
    return calcolaSpendibile(
      previsione: previsioni.first.previsione,
      pianoMancanteCent: piani.datiSufficienti ? piani.piano.mancanteCent : 0,
    );
  }
}
