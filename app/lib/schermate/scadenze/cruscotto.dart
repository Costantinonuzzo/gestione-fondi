// Scadenze: il modulo "Prossime scadenze" del Cruscotto.
part of '../scadenze.dart';

/// Le scadenze dei prossimi 30 giorni (al massimo quattro), per il Cruscotto.
/// "Tutte" apre la pagina delle scadenze; senza niente in arrivo il modulo
/// non occupa spazio.
class ProssimeScadenze extends StatefulWidget {
  const ProssimeScadenze({super.key});

  @override
  State<ProssimeScadenze> createState() => _ProssimeScadenzeState();
}

class _ProssimeScadenzeState extends State<ProssimeScadenze> with Ascolti {
  List<Scadenza>? _elenco;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ascolta('scadenze', Servizi.of(context).archivio.scadenze.scadenze, (s) => _elenco = s);
  }

  @override
  Widget build(BuildContext context) {
    final elenco = _elenco;
    if (elenco == null) return const SizedBox.shrink();
    final oggi = DateTime.now();
    final tra30 = DateTime(oggi.year, oggi.month, oggi.day + 30);
    final vicine = [
      for (final x in elenco)
        if (x.stato.prossima != null && !x.stato.prossima!.isAfter(tra30)) x,
    ]..sort((a, b) => a.stato.prossima!.compareTo(b.stato.prossima!));
    if (vicine.isEmpty) return const SizedBox.shrink();
    final navigatore = Navigator.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TitoloGruppo(
          'Prossime scadenze',
          azione: vicine.length > 4 ? 'Tutte (${vicine.length})' : 'Tutte',
          onAzione: () => navigatore.push(MaterialPageRoute<void>(builder: (_) => const Scadenze())),
        ),
        ElencoRaggruppato(
          children: [
            for (final x in vicine.take(4))
              _RigaScadenza(
                x,
                mostraQuando: true,
                onTap: () => apriEditorScadenza(context, esistente: x),
              ),
          ],
        ),
      ],
    );
  }
}
