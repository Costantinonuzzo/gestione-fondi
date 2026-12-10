import 'package:material_ui/material_ui.dart';

/// Pezzi comuni per costruire le schermate a moduli: titoli dei gruppi,
/// icone colorate, scorciatoie e gruppi di impostazioni.

/// Titolo di un gruppo di riquadri, con un'eventuale azione a destra.
class TitoloGruppo extends StatelessWidget {
  const TitoloGruppo(
    this.titolo, {
    super.key,
    this.azione,
    this.onAzione,
    this.padding = const EdgeInsets.fromLTRB(4, 20, 4, 6),
  });
  final String titolo;
  final String? azione;
  final VoidCallback? onAzione;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            // per lo screen reader e' un'intestazione: si salta di gruppo in gruppo
            child: Semantics(
              header: true,
              child: Text(titolo, style: testo.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ),
          if (azione != null)
            TextButton(
              onPressed: onAzione,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: Text(azione!),
            ),
        ],
      ),
    );
  }
}

/// Icona dentro un quadratino arrotondato del suo colore, attenuato.
class IconaModulo extends StatelessWidget {
  const IconaModulo(this.icona, {super.key, this.colore, this.dimensione = 40});
  final IconData icona;
  final Color? colore;
  final double dimensione;

  @override
  Widget build(BuildContext context) {
    final scuro = Theme.of(context).brightness == Brightness.dark;
    final c = colore ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: dimensione,
      height: dimensione,
      decoration: BoxDecoration(
        color: c.withValues(alpha: scuro ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(dimensione * 0.32),
      ),
      child: Icon(icona, color: c, size: dimensione * 0.55),
    );
  }
}

/// Riga di un modulo del cruscotto: icona colorata, titolo, dettaglio e freccia.
class RigaModulo extends StatelessWidget {
  const RigaModulo({
    super.key,
    required this.icona,
    required this.titolo,
    this.sottotitolo,
    this.colore,
    this.onTap,
    this.coloreSottotitolo,
  });
  final IconData icona;
  final Color? colore;
  final String titolo;
  final String? sottotitolo;
  final Color? coloreSottotitolo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
        leading: IconaModulo(icona, colore: colore),
        title: Text(titolo),
        subtitle: sottotitolo == null || sottotitolo!.isEmpty
            ? null
            : Text(
                sottotitolo!,
                style: coloreSottotitolo == null
                    ? null
                    : testo.bodyMedium?.copyWith(color: coloreSottotitolo),
              ),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

/// Una scorciatoia: icona colorata e nome sotto, in una griglia.
class Scorciatoia {
  const Scorciatoia(this.nome, this.icona, this.colore, this.apri, {this.spiegazione});
  final String nome;
  final IconData icona;
  final Color colore;
  final VoidCallback apri;
  final String? spiegazione;
}

/// Griglia di scorciatoie: quattro per riga sul telefono, di più su schermi larghi.
class GrigliaScorciatoie extends StatelessWidget {
  const GrigliaScorciatoie({super.key, required this.voci});
  final List<Scorciatoia> voci;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: LayoutBuilder(
          builder: (context, vincoli) {
            final perRiga = (vincoli.maxWidth / 78).floor().clamp(3, 8);
            final larghezza = vincoli.maxWidth / perRiga;
            return Wrap(
              children: [
                for (final v in voci)
                  SizedBox(
                    width: larghezza,
                    child: Tooltip(
                      message: v.spiegazione ?? v.nome,
                      child: InkWell(
                        onTap: v.apri,
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                          child: Column(
                            children: [
                              IconaModulo(v.icona, colore: v.colore, dimensione: 46),
                              const SizedBox(height: 6),
                              Text(
                                v.nome,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: testo.labelMedium?.copyWith(height: 1.2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Gruppo di impostazioni: un titolo piccolo colorato e le sue schede.
class GruppoImpostazioni extends StatelessWidget {
  const GruppoImpostazioni({super.key, required this.titolo, required this.children, this.icona});
  final String titolo;
  final IconData? icona;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 6),
          child: Row(
            children: [
              if (icona != null) ...[Icon(icona, size: 18, color: schema.primary), const SizedBox(width: 8)],
              Text(titolo, style: testo.titleSmall?.copyWith(color: schema.primary)),
            ],
          ),
        ),
        ...children,
      ],
    );
  }
}

/// Colonna di contenuto centrata con una larghezza massima comoda da leggere.
class Larghezza extends StatelessWidget {
  const Larghezza({super.key, required this.child, this.massima = 1180});
  final Widget child;
  final double massima;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: massima),
      child: child,
    ),
  );
}
