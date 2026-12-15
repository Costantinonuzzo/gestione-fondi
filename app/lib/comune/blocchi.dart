import 'package:material_ui/material_ui.dart';

import 'tema.dart';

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

/// Colore di un importo: rosso per le uscite, verde per le entrate, neutro
/// per lo zero e per quello che non e' ne' spesa ne' entrata ([neutro], per
/// esempio un giroconto). E' uno dei pochi colori con un significato.
Color coloreImporto(BuildContext context, int centesimi, {bool neutro = false}) {
  final schema = Theme.of(context).colorScheme;
  if (neutro || centesimi == 0) return schema.onSurfaceVariant;
  return centesimi < 0 ? schema.error : ColoriApp.of(context).positivo;
}

/// Un numero chiave di una pagina: titolo piccolo, valore (colorato solo se
/// ha un significato) e una nota facoltativa sotto.
class Numero {
  const Numero(this.titolo, this.valore, {this.nota, this.colore});
  final String titolo;
  final String valore;
  final String? nota;
  final Color? colore;
}

/// Riga di numeri chiave sotto l'intestazione di una pagina, al posto dei
/// riquadri: i numeri stanno sullo sfondo, divisi da una linea sottile.
/// Quando non stanno in una riga vanno a capo, in colonne della stessa
/// larghezza (almeno [larghezzaMinima] punti l'una).
class RigaNumeri extends StatelessWidget {
  const RigaNumeri({super.key, required this.numeri, this.larghezzaMinima = 150, this.padding});
  final List<Numero> numeri;
  final double larghezzaMinima;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    if (numeri.isEmpty) return const SizedBox.shrink();
    final tema = Theme.of(context);
    final linea = tema.dividerTheme.color ?? tema.colorScheme.outlineVariant;
    return Padding(
      padding: padding ?? const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, vincoli) {
          final colonne = (vincoli.maxWidth / larghezzaMinima).floor().clamp(1, numeri.length);
          final righe = <List<Numero>>[
            for (var i = 0; i < numeri.length; i += colonne)
              numeri.sublist(i, (i + colonne).clamp(0, numeri.length)),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (r, riga) in righe.indexed) ...[
                if (r > 0) Divider(height: 17, color: linea),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var c = 0; c < colonne; c++) ...[
                        if (c > 0) VerticalDivider(width: 17, color: linea),
                        Expanded(child: c < riga.length ? _Cifra(riga[c]) : const SizedBox.shrink()),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra(this.n);
  final Numero n;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            n.titolo,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: testo.labelMedium?.copyWith(color: schema.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              n.valore,
              style: testo.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: cifreTabellari,
                color: n.colore ?? schema.onSurface,
              ),
            ),
          ),
          if (n.nota != null && n.nota!.isNotEmpty)
            Text(n.nota!, style: testo.bodySmall?.copyWith(color: schema.onSurfaceVariant)),
        ],
      ),
    );
  }
}
