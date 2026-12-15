import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

export 'vuoto.dart';

/// Pezzi comuni per costruire le schermate a moduli: titoli dei gruppi,
/// icone, scorciatoie, elenchi raggruppati e gruppi di impostazioni.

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
              // bersaglio da 48 punti anche dove la densita' e' compatta
              style: TextButton.styleFrom(tapTargetSize: MaterialTapTargetSize.padded),
              child: Text(azione!),
            ),
        ],
      ),
    );
  }
}

/// Icona dentro un quadratino arrotondato. Di norma in un solo tono (il blu
/// tenue del tema): il colore si passa solo quando ha un significato, cioe'
/// rosso per un problema o una spesa, verde per un'entrata o un traguardo,
/// ambra per un avviso. Così il colore torna a dire qualcosa.
class IconaModulo extends StatelessWidget {
  const IconaModulo(this.icona, {super.key, this.colore, this.dimensione = 40});
  final IconData icona;

  /// Solo un colore con un significato (vedi sopra); null = tono unico.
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
        color: c.withValues(alpha: scuro ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(dimensione * 0.32),
      ),
      child: Icon(icona, color: c, size: dimensione * 0.55),
    );
  }
}

/// Riga di un modulo del cruscotto: icona, titolo, dettaglio e freccia. Da sola
/// e' un riquadro; dentro un [ElencoRaggruppato] diventa una riga dell'elenco.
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

/// Una scorciatoia: icona e nome sotto, in una griglia.
class Scorciatoia {
  const Scorciatoia(this.nome, this.icona, this.apri, {this.spiegazione});
  final String nome;
  final IconData icona;
  final VoidCallback apri;
  final String? spiegazione;
}

/// Griglia di scorciatoie: quattro per riga sul telefono, di più su schermi larghi.
/// Con [unaRiga] tutte le voci stanno in una riga sola (i preferiti del Cruscotto).
class GrigliaScorciatoie extends StatelessWidget {
  const GrigliaScorciatoie({super.key, required this.voci, this.unaRiga = false});
  final List<Scorciatoia> voci;
  final bool unaRiga;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: LayoutBuilder(
          builder: (context, vincoli) {
            final perRiga = unaRiga ? voci.length : (vincoli.maxWidth / 78).floor().clamp(3, 8);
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
                              IconaModulo(v.icona, dimensione: 46),
                              const SizedBox(height: 6),
                              // una parola sola non si spezza a meta' ("Patrimoni-o"): si rimpicciolisce
                              if (v.nome.contains(' '))
                                Text(
                                  v.nome,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: testo.labelMedium?.copyWith(height: 1.2),
                                )
                              else
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(v.nome, maxLines: 1, style: testo.labelMedium?.copyWith(height: 1.2)),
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

/// Gruppo di impostazioni: un titolo piccolo e le sue voci, tutte in un unico
/// riquadro con le righe divise da una linea ([ElencoRaggruppato]).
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
              Semantics(
                header: true,
                child: Text(titolo, style: testo.titleSmall?.copyWith(color: schema.primary)),
              ),
            ],
          ),
        ),
        ElencoRaggruppato(children: children),
      ],
    );
  }
}

/// Elenco raggruppato: voci simili (conti, scadenze, impostazioni) in un solo
/// riquadro, con le righe divise da una linea sottile invece di un riquadro
/// per voce.
///
/// Le righe sono [Card] (come le voci da sole): qui dentro diventano piatte,
/// senza margini e con la linea in alto. Una riga che decide di non mostrarsi
/// (un [SizedBox.shrink]) non lascia linee doppie, e la linea della prima riga
/// resta nascosta sotto il bordo del riquadro.
class ElencoRaggruppato extends StatelessWidget {
  const ElencoRaggruppato({super.key, required this.children, this.titolo, this.dettaglio, this.margine});

  /// Le righe, di solito `Card(child: ListTile(...))`.
  final List<Widget> children;

  /// Titolo piccolo sopra il riquadro, letto come intestazione.
  final String? titolo;

  /// Testo a destra del titolo, per esempio un totale.
  final String? dettaglio;

  final EdgeInsetsGeometry? margine;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final schema = tema.colorScheme;
    final testo = tema.textTheme;
    final linea = tema.dividerTheme.color ?? schema.outlineVariant;
    final riga = tema.cardTheme.copyWith(
      margin: EdgeInsets.zero,
      color: Colors.transparent,
      elevation: 0,
      shape: Border(top: BorderSide(color: linea)),
    );
    final interno = tema.copyWith(
      cardTheme: riga,
      // l'evidenziazione del tocco segue la riga, gli angoli li taglia il riquadro
      listTileTheme: tema.listTileTheme.copyWith(shape: const RoundedRectangleBorder()),
    );
    final riquadro = Padding(
      padding: margine ?? const EdgeInsets.symmetric(vertical: 5),
      // se tutte le righe hanno deciso di non mostrarsi, niente riquadro vuoto
      child: _NienteSeVuoto(
        child: Card(
          margin: EdgeInsets.zero,
          child: Theme(
            data: interno,
            child: Transform.translate(
              // la linea della prima riga finisce sotto il bordo del riquadro
              offset: const Offset(0, -1),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ),
      ),
    );
    if (titolo == null) return riquadro;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(titolo!, style: testo.labelLarge?.copyWith(color: schema.onSurfaceVariant)),
                ),
              ),
              if (dettaglio != null)
                Text(
                  dettaglio!,
                  style: testo.labelLarge?.copyWith(
                    color: schema.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
        riquadro,
      ],
    );
  }
}

/// Non disegna niente se il figlio non ha altezza (un riquadro senza righe).
class _NienteSeVuoto extends SingleChildRenderObjectWidget {
  const _NienteSeVuoto({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderNienteSeVuoto();
}

class _RenderNienteSeVuoto extends RenderProxyBox {
  bool get _vuoto => size.height < 1;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_vuoto) super.paint(context, offset);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !_vuoto && super.hitTest(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!_vuoto) super.visitChildrenForSemantics(visitor);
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
