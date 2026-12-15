import 'package:material_ui/material_ui.dart';

import 'fab.dart' show schermoStretto;

/// Intestazione di pagina: nella barra in alto il titolo, al massimo due
/// azioni con il nome e un menu "Altre azioni" per il resto. I numeri chiave
/// della pagina vanno sotto, in una [RigaNumeri] (comune/blocchi.dart).

/// Un'azione della barra in alto.
class AzionePagina {
  const AzionePagina(this.nome, this.icona, this.onPressed, {this.pericolosa = false});
  final String nome;
  final IconData icona;

  /// null = per ora non si puo' (l'azione resta, spenta).
  final VoidCallback? onPressed;

  /// Elimina, esci: nel menu in rosso e in fondo.
  final bool pericolosa;
}

/// Le azioni della barra in alto: le [principali] (al massimo due) restano
/// in vista, con il nome sugli schermi larghi e come icona con il nome nel
/// suggerimento sul telefono; le [altre] vanno nel menu, con le scritte.
class AzioniPagina extends StatelessWidget {
  const AzioniPagina({super.key, this.principali = const [], this.altre = const [], this.prima = const []})
    : assert(principali.length <= 2, 'al massimo due azioni in vista');

  final List<AzionePagina> principali;
  final List<AzionePagina> altre;

  /// Controlli da mettere prima delle azioni (per esempio la scelta della sezione).
  final List<Widget> prima;

  @override
  Widget build(BuildContext context) {
    final stretto = schermoStretto(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...prima,
        for (final a in principali)
          if (stretto)
            IconButton(tooltip: a.nome, onPressed: a.onPressed, icon: Icon(a.icona))
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: TextButton.icon(onPressed: a.onPressed, icon: Icon(a.icona, size: 20), label: Text(a.nome)),
            ),
        if (altre.isNotEmpty) MenuAltro(voci: altre),
        const SizedBox(width: 4),
      ],
    );
  }
}

/// Menu "Altre azioni" (i tre puntini): ogni voce ha icona e nome, quelle
/// pericolose in fondo e in rosso.
class MenuAltro extends StatelessWidget {
  const MenuAltro({super.key, required this.voci, this.tooltip = 'Altre azioni'});
  final List<AzionePagina> voci;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final ordinate = [...voci.where((v) => !v.pericolosa), ...voci.where((v) => v.pericolosa)];
    return PopupMenuButton<int>(
      tooltip: tooltip,
      icon: const Icon(Icons.more_vert),
      onSelected: (i) => ordinate[i].onPressed?.call(),
      itemBuilder: (context) => [
        for (final (i, v) in ordinate.indexed) ...[
          if (v.pericolosa && i > 0 && !ordinate[i - 1].pericolosa) const PopupMenuDivider(),
          PopupMenuItem<int>(
            value: i,
            enabled: v.onPressed != null,
            child: Row(
              children: [
                Icon(v.icona, size: 20, color: v.pericolosa ? schema.error : schema.onSurfaceVariant),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(v.nome, style: v.pericolosa ? TextStyle(color: schema.error) : null),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
