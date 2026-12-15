import 'package:material_ui/material_ui.dart';

/// Cifre tutte larghe uguali, per gli importi in colonna.
const cifreTabellari = [FontFeature.tabularFigures()];

/// Riquadro con un titolo (letto come intestazione dallo screen reader), il
/// contenuto e una nota facoltativa sotto. Usato nelle pagine di dettaglio
/// (mutuo, investimenti).
class SchedaSezione extends StatelessWidget {
  const SchedaSezione({super.key, required this.titolo, required this.child, this.nota});
  final String titolo;
  final Widget child;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(titolo, style: testo.titleMedium)),
            const SizedBox(height: 10),
            child,
            if (nota != null) ...[const SizedBox(height: 8), Text(nota!, style: testo.bodySmall)],
          ],
        ),
      ),
    );
  }
}

/// Un numero in evidenza in una piccola scheda: titolo, valore (colorato se
/// serve) e una nota sotto. Da 200 a 280 punti di larghezza, da mettere in un Wrap.
class RiquadroDato extends StatelessWidget {
  const RiquadroDato({super.key, required this.titolo, required this.valore, this.nota, this.colore});
  final String titolo;
  final String valore;
  final String? nota;
  final Color? colore;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titolo, style: testo.labelMedium?.copyWith(color: schema.onSurfaceVariant)),
              const SizedBox(height: 4),
              Text(valore, style: testo.titleMedium?.copyWith(fontFeatures: cifreTabellari, color: colore)),
              if (nota != null && nota!.isNotEmpty) Text(nota!, style: testo.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
