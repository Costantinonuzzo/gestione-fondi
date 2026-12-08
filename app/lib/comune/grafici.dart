import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'formati.dart';

/// Colori dei grafici: due serie della palette categoriale validata (blu e
/// arancione, distinguibili anche con daltonismo), con un passo dedicato al
/// tema scuro. Il testo usa sempre i colori del tema, mai quelli delle serie.
class ColoriGrafici {
  const ColoriGrafici._(this.serie1, this.serie2, this.griglia, this.traccia);

  /// Prima serie (entrate) e colore unico delle barre ordinate.
  final Color serie1;

  /// Seconda serie (uscite).
  final Color serie2;
  final Color griglia;

  /// Fondo delle barre orizzontali.
  final Color traccia;

  static ColoriGrafici of(BuildContext context) {
    final scuro = Theme.of(context).brightness == Brightness.dark;
    final schema = Theme.of(context).colorScheme;
    return scuro
        ? ColoriGrafici._(
            const Color(0xFF338CED),
            const Color(0xFFE76624),
            schema.outlineVariant.withValues(alpha: 0.5),
            schema.surfaceContainerHighest,
          )
        : ColoriGrafici._(
            const Color(0xFF257DE0),
            const Color(0xFFF47230),
            schema.outlineVariant.withValues(alpha: 0.6),
            schema.surfaceContainerHighest,
          );
  }
}

/// Importo compatto per assi ed etichette: 950 €, 1,2k €, 12k €.
String euroCompatto(int centesimi) {
  final euro = centesimi / 100;
  final a = euro.abs();
  if (a >= 1000) {
    final k = a / 1000;
    final testo = k >= 10 ? k.round().toString() : k.toStringAsFixed(1).replaceAll('.', ',');
    return '${euro < 0 ? '-' : ''}${testo.replaceAll(',0', '')}k €';
  }
  return '${euro.round()} €';
}

class VoceBarra {
  const VoceBarra({
    required this.etichetta,
    required this.valoreCent,
    this.icona,
    this.coloreIcona,
    this.onTap,
  });
  final String etichetta;

  /// Valore positivo da confrontare (es. spesa in valore assoluto).
  final int valoreCent;
  final IconData? icona;
  final Color? coloreIcona;
  final VoidCallback? onTap;
}

/// Barre orizzontali ordinate dalla piu' grande, un solo colore: per
/// confrontare le parti di un totale (es. spese per categoria).
/// Ogni riga riporta nome, importo e quota: la lista e' anche la tabella.
class BarreOrdinate extends StatelessWidget {
  const BarreOrdinate({super.key, required this.voci, this.massimoRighe = 12, this.altre});
  final List<VoceBarra> voci;
  final int massimoRighe;

  /// Etichetta della riga che raccoglie la coda (default "Altre N categorie").
  final String Function(int n)? altre;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriGrafici.of(context);
    final testo = Theme.of(context).textTheme;
    final ordinate = [...voci.where((v) => v.valoreCent > 0)]
      ..sort((a, b) => b.valoreCent.compareTo(a.valoreCent));
    if (ordinate.isEmpty) return const SizedBox.shrink();
    final totale = ordinate.fold<int>(0, (t, v) => t + v.valoreCent);
    // oltre il limite, la coda confluisce in "Altro"
    final mostrate = ordinate.length <= massimoRighe
        ? ordinate
        : [
            ...ordinate.take(massimoRighe - 1),
            VoceBarra(
              etichetta: (altre ?? (n) => 'Altre $n categorie')(ordinate.length - massimoRighe + 1),
              valoreCent: ordinate.skip(massimoRighe - 1).fold(0, (t, v) => t + v.valoreCent),
              icona: Icons.more_horiz,
            ),
          ];
    final massimo = mostrate.first.valoreCent;
    return Column(
      children: [
        for (final v in mostrate)
          InkWell(
            onTap: v.onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Row(
                children: [
                  Icon(v.icona ?? Icons.label_outline, size: 20, color: v.coloreIcona),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                v.etichetta,
                                style: testo.bodyMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              euro(v.valoreCent),
                              style: testo.bodyMedium?.copyWith(
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            SizedBox(
                              width: 52,
                              child: Text(
                                '${(v.valoreCent * 100 / totale).round()}%',
                                textAlign: TextAlign.right,
                                style: testo.bodySmall,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        LayoutBuilder(
                          builder: (context, vincoli) => Stack(
                            children: [
                              Container(
                                height: 8,
                                decoration: BoxDecoration(
                                  color: colori.traccia,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              Container(
                                height: 8,
                                width: math.max(4, vincoli.maxWidth * v.valoreCent / massimo),
                                decoration: BoxDecoration(
                                  color: colori.serie1,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (v.onTap != null) const Icon(Icons.chevron_right, size: 20),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class PuntoMese {
  const PuntoMese(this.mese, this.entrateCent, this.usciteCent);
  final DateTime mese;
  final int entrateCent;

  /// Uscite in valore assoluto.
  final int usciteCent;
  int get risparmioCent => entrateCent - usciteCent;
}

/// Colonne affiancate di entrate e uscite per mese, su un solo asse.
/// Passando il mouse (o tenendo premuto) su un mese compaiono i valori.
class ColonneMensili extends StatelessWidget {
  const ColonneMensili({super.key, required this.punti, this.altezza = 220, this.onTapMese});
  final List<PuntoMese> punti;
  final double altezza;
  final ValueChanged<DateTime>? onTapMese;

  static final _mese = DateFormat('MMM', 'it_IT');
  static final _meseAnno = DateFormat('MMMM yyyy', 'it_IT');

  /// Passo "tondo" della griglia (1, 2, 2,5 o 5 per una potenza di 10) e
  /// numero di linee, cosi' che l'asse copra il valore massimo con 3-5 linee.
  static (int passo, int linee) _asse(int massimoCent) {
    if (massimoCent <= 0) return (10000, 4);
    final grezzo = massimoCent / 100 / 4;
    final potenza = math.pow(10, (math.log(grezzo) / math.ln10).floor()).toDouble();
    var passo = 10 * potenza;
    for (final m in [1, 2, 2.5, 5]) {
      if (m * potenza >= grezzo) {
        passo = m * potenza;
        break;
      }
    }
    final passoCent = (passo * 100).round();
    return (passoCent, (massimoCent / passoCent).ceil());
  }

  @override
  Widget build(BuildContext context) {
    final colori = ColoriGrafici.of(context);
    final testo = Theme.of(context).textTheme;
    final (passo, linee) = _asse(
      punti.fold<int>(0, (m, p) => math.max(m, math.max(p.entrateCent, p.usciteCent))),
    );
    final massimo = passo * linee;

    Widget legenda(Color c, String nome) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(nome, style: testo.bodySmall),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: 16, children: [legenda(colori.serie1, 'Entrate'), legenda(colori.serie2, 'Uscite')]),
        const SizedBox(height: 12),
        SizedBox(
          height: altezza,
          child: LayoutBuilder(
            builder: (context, v) {
              const sopra = 10.0; // spazio per l'etichetta della linea piu' alta
              final area = v.maxHeight - 24 - sopra; // sotto: i nomi dei mesi
              double y(int i) => sopra + area * (1 - i / linee);
              return Stack(
                children: [
                  // griglia e asse dei valori, dietro alle colonne
                  for (var i = 0; i <= linee; i++) ...[
                    Positioned(
                      left: 58,
                      right: 0,
                      top: y(i),
                      child: Container(height: 1, color: colori.griglia),
                    ),
                    Positioned(
                      left: 0,
                      width: 52,
                      top: y(i) - 8,
                      child: Text(
                        euroCompatto(passo * i),
                        textAlign: TextAlign.right,
                        style: testo.labelSmall,
                      ),
                    ),
                  ],
                  Positioned(
                    left: 58,
                    right: 0,
                    top: sopra,
                    bottom: 0,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final p in punti)
                          Expanded(
                            child: Tooltip(
                              message:
                                  '${_meseAnno.format(p.mese)}\n'
                                  'Entrate ${euro(p.entrateCent)}\n'
                                  'Uscite ${euro(p.usciteCent)}\n'
                                  'Risparmio ${euro(p.risparmioCent)}',
                              waitDuration: const Duration(milliseconds: 150),
                              child: InkWell(
                                onTap: onTapMese == null ? null : () => onTapMese!(p.mese),
                                child: Column(
                                  children: [
                                    SizedBox(
                                      height: area,
                                      child: LayoutBuilder(
                                        builder: (context, c) {
                                          double h(int cent) =>
                                              cent <= 0 ? 0 : math.max(2, area * cent / massimo);
                                          final larghezza = math.min(
                                            24.0,
                                            math.max(4.0, (c.maxWidth - 8) / 2 - 1),
                                          );
                                          Widget barra(int cent, Color colore) => Container(
                                            width: larghezza,
                                            height: h(cent),
                                            decoration: BoxDecoration(
                                              color: colore,
                                              borderRadius: const BorderRadius.vertical(
                                                top: Radius.circular(4),
                                              ),
                                            ),
                                          );
                                          return Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              barra(p.entrateCent, colori.serie1),
                                              const SizedBox(width: 2), // spazio tra le colonne affiancate
                                              barra(p.usciteCent, colori.serie2),
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                    SizedBox(
                                      height: 24,
                                      child: Center(
                                        child: Text(_mese.format(p.mese), style: testo.labelSmall),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
