import 'package:material_ui/material_ui.dart';

/// Barra di ricerca e filtri: una riga sola sotto il titolo della pagina, con
/// la casella di ricerca e, dentro la casella, il bottone dei filtri (con il
/// numero di quelli attivi) ed eventuali altre azioni. I filtri attivi si
/// mostrano sotto, come pastiglie da togliere ([PastiglieFiltri]).
class BarraRicerca extends StatelessWidget implements PreferredSizeWidget {
  const BarraRicerca({
    super.key,
    required this.controller,
    required this.suggerimento,
    required this.onChanged,
    this.filtriAttivi = 0,
    this.onFiltri,
    this.azioni = const [],
  });

  final TextEditingController controller;

  /// Il testo grigio nella casella vuota, per esempio "Cerca movimenti…".
  final String suggerimento;
  final ValueChanged<String> onChanged;

  /// Quanti filtri sono attivi: compaiono sul bottone dei filtri.
  final int filtriAttivi;

  /// Apre i filtri; null = la pagina non ne ha.
  final VoidCallback? onFiltri;

  /// Bottoni in piu' dentro la casella, prima dei filtri (icone con suggerimento).
  final List<Widget> azioni;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: SearchBar(
      controller: controller,
      hintText: suggerimento,
      leading: const Icon(Icons.search),
      onChanged: onChanged,
      padding: const WidgetStatePropertyAll(EdgeInsets.only(left: 16, right: 4)),
      trailing: [
        if (controller.text.isNotEmpty)
          IconButton(
            tooltip: 'Cancella la ricerca',
            onPressed: () {
              controller.clear();
              onChanged('');
            },
            icon: const Icon(Icons.close),
          ),
        ...azioni,
        if (onFiltri != null)
          IconButton(
            tooltip: switch (filtriAttivi) {
              0 => 'Filtri',
              1 => 'Filtri: 1 attivo',
              _ => 'Filtri: $filtriAttivi attivi',
            },
            isSelected: filtriAttivi > 0,
            onPressed: onFiltri,
            icon: Badge(
              isLabelVisible: filtriAttivi > 0,
              label: Text('$filtriAttivi'),
              child: const Icon(Icons.tune),
            ),
          ),
      ],
    ),
  );
}

/// Un filtro attivo: il nome sulla pastiglia, cosa fa il tocco e come si toglie.
class FiltroAttivo {
  const FiltroAttivo(this.nome, {required this.togli, this.apri, this.icona});
  final String nome;
  final VoidCallback togli;
  final VoidCallback? apri;
  final IconData? icona;
}

/// I filtri attivi come pastiglie con la crocetta. Niente da mostrare se non
/// ce n'e' nessuno: la pagina resta pulita.
class PastiglieFiltri extends StatelessWidget {
  const PastiglieFiltri({super.key, required this.filtri, this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 0)});
  final List<FiltroAttivo> filtri;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    if (filtri.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final f in filtri)
            InputChip(
              avatar: f.icona == null ? null : Icon(f.icona, size: 18),
              label: Text(f.nome),
              onPressed: f.apri,
              onDeleted: f.togli,
              deleteButtonTooltipMessage: 'Togli il filtro',
            ),
        ],
      ),
    );
  }
}

/// Striscia che chiede attenzione (ambra), solo quando c'e' davvero qualcosa
/// da fare: per esempio i movimenti da categorizzare. Si tocca tutta.
class StrisciaDaFare extends StatelessWidget {
  const StrisciaDaFare({
    super.key,
    required this.testo,
    required this.azione,
    required this.onTap,
    this.icona = Icons.label_important_outline,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 0),
  });
  final String testo;
  final String azione;
  final VoidCallback onTap;
  final IconData icona;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final stile = Theme.of(context).textTheme;
    return Padding(
      padding: padding,
      child: Material(
        color: schema.tertiaryContainer,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Semantics(
            button: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                child: Row(
                  children: [
                    Icon(icona, size: 20, color: schema.onTertiaryContainer),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(testo, style: stile.bodyMedium?.copyWith(color: schema.onTertiaryContainer)),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      azione,
                      style: stile.labelLarge?.copyWith(
                        color: schema.onTertiaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
