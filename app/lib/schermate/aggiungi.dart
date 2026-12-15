import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../comune/moduli.dart';
import '../comune/tema.dart';
import '../dati/servizi.dart';
import 'nuovo_movimento.dart';
import 'scadenze.dart';

/// Il foglio "Aggiungi" del bottone +: spesa, entrata, trasferimento,
/// scontrino (dove si puo' fotografare) e scadenza, ognuna con una riga
/// che spiega quando usarla.
Future<void> apriAggiungi(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (foglio) => _FoglioAggiungi(pagina: context),
);

class _FoglioAggiungi extends StatelessWidget {
  const _FoglioAggiungi({required this.pagina});

  /// La pagina da cui si e' aperto il foglio: le schede si aprono da li',
  /// dopo che il foglio si e' chiuso.
  final BuildContext pagina;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final lettore = Servizi.of(context).lettore;
    void scegli(Future<void> Function() apri) {
      Navigator.pop(context);
      unawaited(apri());
    }

    Widget voce(String nome, String spiegazione, IconData icona, VoidCallback onTap, {Color? colore}) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: IconaModulo(icona, colore: colore),
      title: Text(nome),
      subtitle: Text(spiegazione),
      onTap: onTap,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Semantics(
              header: true,
              child: Text(
                'Aggiungi',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          voce(
            'Spesa',
            'Un pagamento con la carta, in contanti o con un bonifico',
            Icons.arrow_upward_rounded,
            colore: schema.error,
            () => scegli(() => apriNuovoMovimento(pagina)),
          ),
          voce(
            'Entrata',
            'Lo stipendio, un rimborso, un regalo',
            Icons.arrow_downward_rounded,
            colore: ColoriApp.of(context).positivo,
            () => scegli(() => apriNuovoMovimento(pagina, tipo: TipoInserimento.entrata)),
          ),
          voce(
            'Trasferimento',
            'Da un tuo conto a un altro, anche un prelievo al bancomat',
            Icons.swap_horiz_rounded,
            () => scegli(() => apriNuovoMovimento(pagina, tipo: TipoInserimento.trasferimento)),
          ),
          if (lettore != null)
            voce(
              'Scontrino',
              'Fotografalo: importo, data e negozio li legge l\'app',
              Icons.document_scanner_outlined,
              () => scegli(() => apriNuovoMovimento(pagina, leggiScontrino: true)),
            ),
          voce(
            'Scadenza',
            'Una spesa o un\'entrata che si ripete: affitto, bollette, abbonamenti',
            Icons.event_repeat_rounded,
            () => scegli(() => apriEditorScadenza(pagina)),
          ),
        ],
      ),
    );
  }
}
