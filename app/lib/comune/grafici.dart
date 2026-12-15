import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'formati.dart';
import 'vuoto.dart';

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

/// Etichette dell'asse dei valori: compatte (12k €) finche' restano diverse
/// fra loro, altrimenti in euro interi (10.050 €) per scale strette, o con i
/// centesimi (0,20 €) per grandezze piccole come gli interessi di un mese.
List<String> etichetteAsse(List<int> valori) {
  final compatte = [for (final v in valori) euroCompatto(v)];
  if (compatte.toSet().length == compatte.length) return compatte;
  final f = NumberFormat('#,##0', 'it_IT');
  final interi = [for (final v in valori) '${f.format(v / 100)} €'];
  if (interi.toSet().length == interi.length) return interi;
  final c = NumberFormat('#,##0.00', 'it_IT');
  return [for (final v in valori) '${c.format(v / 100)} €'];
}

class VoceBarra {
  const VoceBarra({
    required this.etichetta,
    required this.valoreCent,
    this.icona,
    this.colorePallino,
    this.onTap,
  });
  final String etichetta;

  /// Valore positivo da confrontare (es. spesa in valore assoluto).
  final int valoreCent;
  final IconData? icona;

  /// Colore della categoria: un pallino accanto al nome (l'icona resta neutra).
  final Color? colorePallino;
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
              // 48 punti di altezza: la riga si tocca bene anche col dito
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                children: [
                  Icon(v.icona ?? Icons.label_outline, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            // il colore della categoria vive solo qui, nel pallino del grafico
                            if (v.colorePallino case final c?)
                              Container(
                                width: 8,
                                height: 8,
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                              ),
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
  const ColonneMensili({
    super.key,
    required this.punti,
    this.altezza = 220,
    this.onTapMese,
    this.serieUnica,
    this.formatoAsse,
    this.formatoValore = euro,
  });
  final List<PuntoMese> punti;
  final double altezza;
  final ValueChanged<DateTime>? onTapMese;

  /// Testo dei valori dell'asse, in centesimi (per grandezze diverse dagli
  /// euro: valore x 100). Senza, le etichette di [etichetteAsse].
  final String Function(int centesimi)? formatoAsse;
  final String Function(int centesimi) formatoValore;

  /// Con un nome (es. "Spesa") mostra solo le uscite, in una serie, senza legenda.
  final String? serieUnica;

  static final _mese = DateFormat('MMM', 'it_IT');
  static final _meseAnno = DateFormat('MMMM yyyy', 'it_IT');

  static int _passoEtichette(double larghezzaColonna) => larghezzaColonna >= 30
      ? 1
      : larghezzaColonna >= 17
      ? 2
      : 3;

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
      punti.fold<int>(
        0,
        (m, p) => math.max(m, serieUnica != null ? p.usciteCent : math.max(p.entrateCent, p.usciteCent)),
      ),
    );
    final massimo = passo * linee;
    final formato = formatoAsse;
    final asse = formato == null
        ? etichetteAsse([for (var i = 0; i <= linee; i++) passo * i])
        : [for (var i = 0; i <= linee; i++) formato(passo * i)];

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
        if (serieUnica == null) ...[
          Wrap(spacing: 16, children: [legenda(colori.serie1, 'Entrate'), legenda(colori.serie2, 'Uscite')]),
          const SizedBox(height: 12),
        ],
        SizedBox(
          height: altezza,
          child: LayoutBuilder(
            builder: (context, v) {
              const sopra = 10.0; // spazio per l'etichetta della linea piu' alta
              final area = v.maxHeight - 24 - sopra; // sotto: i nomi dei mesi
              // colonne strette (telefono): un nome di mese ogni due o tre, l'ultimo sempre
              final larghezzaColonna = (v.maxWidth - 58) / punti.length;
              final passo = _passoEtichette(larghezzaColonna);
              // sotto i 44 punti una colonna non si tocca bene: resta il tooltip tenendo premuto
              final toccabile = onTapMese != null && larghezzaColonna >= 44;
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
                      child: Text(asse[i], textAlign: TextAlign.right, style: testo.labelSmall),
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
                        for (final (i, p) in punti.indexed)
                          Expanded(
                            child: Tooltip(
                              message: serieUnica != null
                                  ? '${_meseAnno.format(p.mese)}\n$serieUnica ${formatoValore(p.usciteCent)}'
                                  : '${_meseAnno.format(p.mese)}\n'
                                        'Entrate ${euro(p.entrateCent)}\n'
                                        'Uscite ${euro(p.usciteCent)}\n'
                                        'Risparmio ${euro(p.risparmioCent)}',
                              waitDuration: const Duration(milliseconds: 150),
                              child: InkWell(
                                onTap: toccabile ? () => onTapMese!(p.mese) : null,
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
                                            math.max(
                                              4.0,
                                              (c.maxWidth - 8) / (serieUnica != null ? 1 : 2) - 1,
                                            ),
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
                                            children: serieUnica != null
                                                ? [barra(p.usciteCent, colori.serie1)]
                                                : [
                                                    barra(p.entrateCent, colori.serie1),
                                                    const SizedBox(
                                                      width: 2,
                                                    ), // spazio tra le colonne affiancate
                                                    barra(p.usciteCent, colori.serie2),
                                                  ],
                                          );
                                        },
                                      ),
                                    ),
                                    SizedBox(
                                      height: 24,
                                      child: Center(
                                        child: Text(
                                          (punti.length - 1 - i) % passo == 0 ? _mese.format(p.mese) : '',
                                          style: testo.labelSmall,
                                        ),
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

/// Una serie del grafico a linee: un valore per giorno, null dove manca.
class SerieLinea {
  const SerieLinea(this.nome, this.valori, this.colore, {this.area = false});
  final String nome;
  final List<int?> valori;
  final Color colore;

  /// Riempie leggermente sotto la linea (solo per una serie sola).
  final bool area;
}

/// Fascia tra due andamenti (es. la previsione nei casi di spese piu' alte o
/// piu' basse del solito), disegnata come un'area leggera dietro alle linee.
class FasciaLinee {
  const FasciaLinee(this.nome, this.basso, this.alto, this.colore);
  final String nome;
  final List<int?> basso;
  final List<int?> alto;
  final Color colore;
}

/// Scala "tonda" dell'asse dei valori: inizio, passo e numero di linee.
(int inizio, int passo, int linee) scalaValori(int minimo, int massimo) {
  if (massimo < minimo) (minimo, massimo) = (massimo, minimo);
  var ampiezza = massimo - minimo;
  if (ampiezza == 0) ampiezza = math.max(10000, massimo.abs() ~/ 10);
  final grezzo = ampiezza / 100 / 4;
  final potenza = math.pow(10, (math.log(grezzo) / math.ln10).floor()).toDouble();
  var passo = 10 * potenza;
  for (final m in [1, 2, 2.5, 5]) {
    if (m * potenza >= grezzo) {
      passo = m * potenza;
      break;
    }
  }
  final passoCent = math.max(100, (passo * 100).round());
  final inizio = (minimo / passoCent).floor() * passoCent;
  final linee = math.max(1, ((massimo - inizio) / passoCent).ceil());
  return (inizio, passoCent, linee);
}

/// Linee dei saldi giorno per giorno, su un solo asse in euro. Passando il
/// mouse (o col dito) compaiono la data e i valori di ogni serie.
class LineeSaldi extends StatefulWidget {
  const LineeSaldi({super.key, required this.giorni, required this.serie, this.altezza = 240, this.fascia});
  final List<DateTime> giorni;
  final List<SerieLinea> serie;
  final double altezza;

  /// Fascia disegnata dietro alle linee (opzionale).
  final FasciaLinee? fascia;

  @override
  State<LineeSaldi> createState() => _LineeSaldiState();
}

class _LineeSaldiState extends State<LineeSaldi> {
  int? _indice;

  static const _sinistra = 58.0;
  static const _sotto = 24.0;
  static const _sopra = 10.0;
  static final _mese = DateFormat('MMM', 'it_IT');
  static final _giornoMese = DateFormat('d MMM', 'it_IT');
  static final _dataLunga = DateFormat('EEE d MMMM yyyy', 'it_IT');

  void _punta(Offset p, double larghezza) {
    final n = widget.giorni.length;
    if (n == 0) return;
    final x = (p.dx - _sinistra).clamp(0.0, larghezza - _sinistra);
    final i = n == 1 ? 0 : (x / (larghezza - _sinistra) * (n - 1)).round().clamp(0, n - 1);
    if (i != _indice) setState(() => _indice = i);
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final colori = ColoriGrafici.of(context);
    final valori = [
      for (final s in widget.serie) ...s.valori.whereType<int>(),
      ...?widget.fascia?.basso.whereType<int>(),
      ...?widget.fascia?.alto.whereType<int>(),
    ];
    if (valori.isEmpty || widget.giorni.isEmpty) {
      return SizedBox(
        height: widget.altezza,
        child: const StatoVuoto(icona: Icons.show_chart, testo: 'Nessun saldo da mostrare nel periodo', compatto: true),
      );
    }
    final (inizio, passo, linee) = scalaValori(valori.reduce(math.min), valori.reduce(math.max));
    final asse = etichetteAsse([for (var k = 0; k <= linee; k++) inizio + passo * k]);

    Widget legenda(SerieLinea s) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: s.colore, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(s.nome, style: testo.bodySmall),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.serie.length > 1 || widget.fascia != null) ...[
          Wrap(
            spacing: 16,
            children: [
              for (final s in widget.serie) legenda(s),
              if (widget.fascia case final f?)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: f.colore.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(f.nome, style: testo.bodySmall),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        // per lo screen reader il grafico e' una frase: periodo, da dove a dove
        // va ogni serie, minimo e massimo
        Semantics(
          label: _descrizione(),
          container: true,
          excludeSemantics: true,
          child: SizedBox(
            height: widget.altezza,
            child: LayoutBuilder(
              builder: (context, v) {
                final area = v.maxHeight - _sotto - _sopra;
                double y(int cent) => _sopra + area * (1 - (cent - inizio) / (passo * linee));
                final n = widget.giorni.length;
                double x(int i) => _sinistra + (n == 1 ? 0 : (v.maxWidth - _sinistra) * i / (n - 1));

                // etichette dei giorni: inizio mese, o una a settimana nei periodi brevi
                final etichette = <(int, String)>[];
                final breve = n <= 45;
                double ultima = -100;
                for (var i = 0; i < n; i++) {
                  final g = widget.giorni[i];
                  final segna = breve ? (i % 7 == 0) : g.day == 1;
                  if (segna && x(i) - ultima >= 44) {
                    etichette.add((i, breve ? _giornoMese.format(g) : _mese.format(g)));
                    ultima = x(i);
                  }
                }

                final i = _indice;
                return MouseRegion(
                  onHover: (e) => _punta(e.localPosition, v.maxWidth),
                  onExit: (_) => setState(() => _indice = null),
                  child: GestureDetector(
                    onPanDown: (e) => _punta(e.localPosition, v.maxWidth),
                    onPanUpdate: (e) => _punta(e.localPosition, v.maxWidth),
                    onPanEnd: (_) => setState(() => _indice = null),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _PittoreLinee(
                              serie: widget.serie,
                              fascia: widget.fascia,
                              x: x,
                              y: y,
                              righe: [for (var k = 0; k <= linee; k++) y(inizio + passo * k)],
                              sinistra: _sinistra,
                              fondo: _sopra + area,
                              griglia: colori.griglia,
                              superficie: schema.surface,
                              indice: i,
                              croce: schema.onSurfaceVariant,
                            ),
                          ),
                        ),
                        for (var k = 0; k <= linee; k++)
                          Positioned(
                            left: 0,
                            width: _sinistra - 6,
                            top: y(inizio + passo * k) - 8,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(asse[k], maxLines: 1, style: testo.labelSmall),
                            ),
                          ),
                        for (final (k, etichetta) in etichette)
                          Positioned(
                            left: x(k) - 30,
                            width: 60,
                            bottom: 0,
                            height: _sotto - 4,
                            child: Text(etichetta, textAlign: TextAlign.center, style: testo.labelSmall),
                          ),
                        if (i != null)
                          Positioned(
                            left: x(i) > v.maxWidth / 2 ? null : x(i) + 12,
                            right: x(i) > v.maxWidth / 2 ? v.maxWidth - x(i) + 12 : null,
                            top: _sopra,
                            child: IgnorePointer(
                              child: Material(
                                elevation: 2,
                                color: schema.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(_dataLunga.format(widget.giorni[i]), style: testo.labelMedium),
                                      for (final s in widget.serie)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 8,
                                              height: 8,
                                              decoration: BoxDecoration(
                                                color: s.colore,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              '${s.nome}  ${s.valori[i] == null ? '–' : euro(s.valori[i]!)}',
                                              style: testo.bodySmall?.copyWith(
                                                fontFeatures: const [FontFeature.tabularFigures()],
                                              ),
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  String _descrizione() {
    final g = widget.giorni;
    final b = StringBuffer('Grafico dal ${_dataLunga.format(g.first)} al ${_dataLunga.format(g.last)}.');
    for (final s in widget.serie) {
      final valori = s.valori.whereType<int>().toList();
      if (valori.isEmpty) continue;
      b.write(
        ' ${s.nome}: da ${euro(valori.first)} a ${euro(valori.last)}, '
        'minimo ${euro(valori.reduce(math.min))}, massimo ${euro(valori.reduce(math.max))}.',
      );
    }
    if (widget.fascia case final f?) {
      final basso = f.basso.whereType<int>().toList();
      final alto = f.alto.whereType<int>().toList();
      if (basso.isNotEmpty && alto.isNotEmpty) {
        b.write(' ${f.nome}: alla fine tra ${euro(basso.last)} e ${euro(alto.last)}.');
      }
    }
    return b.toString();
  }
}

class _PittoreLinee extends CustomPainter {
  _PittoreLinee({
    required this.serie,
    this.fascia,
    required this.x,
    required this.y,
    required this.righe,
    required this.sinistra,
    required this.fondo,
    required this.griglia,
    required this.superficie,
    required this.indice,
    required this.croce,
  });

  final List<SerieLinea> serie;
  final FasciaLinee? fascia;
  final double Function(int) x;
  final double Function(int) y;
  final List<double> righe;
  final double sinistra;
  final double fondo;
  final Color griglia;
  final Color superficie;
  final int? indice;
  final Color croce;

  @override
  void paint(Canvas canvas, Size size) {
    final pennelloGriglia = Paint()
      ..color = griglia
      ..strokeWidth = 1;
    for (final r in righe) {
      canvas.drawLine(Offset(sinistra, r), Offset(size.width, r), pennelloGriglia);
    }
    // la fascia, dietro alle linee: dal basso all'alto e ritorno, dove entrambi ci sono
    if (fascia case final f?) {
      final punti = <(Offset, Offset)>[];
      for (var i = 0; i < f.basso.length && i < f.alto.length; i++) {
        final b = f.basso[i];
        final a = f.alto[i];
        if (b == null || a == null) continue;
        punti.add((Offset(x(i), y(b)), Offset(x(i), y(a))));
      }
      if (punti.length > 1) {
        final area = Path()..moveTo(punti.first.$1.dx, punti.first.$1.dy);
        for (final (b, _) in punti.skip(1)) {
          area.lineTo(b.dx, b.dy);
        }
        for (final (_, a) in punti.reversed) {
          area.lineTo(a.dx, a.dy);
        }
        area.close();
        canvas.drawPath(area, Paint()..color = f.colore.withValues(alpha: 0.18));
      }
    }
    for (final s in serie) {
      final tratti = <List<Offset>>[];
      List<Offset>? corrente;
      for (var i = 0; i < s.valori.length; i++) {
        final v = s.valori[i];
        if (v == null) {
          corrente = null;
          continue;
        }
        corrente ??= (tratti..add([])).last;
        corrente.add(Offset(x(i), y(v)));
      }
      for (final t in tratti) {
        if (s.area && t.length > 1) {
          final area = Path()..moveTo(t.first.dx, fondo);
          for (final p in t) {
            area.lineTo(p.dx, p.dy);
          }
          area
            ..lineTo(t.last.dx, fondo)
            ..close();
          canvas.drawPath(area, Paint()..color = s.colore.withValues(alpha: 0.12));
        }
        final linea = Path()..moveTo(t.first.dx, t.first.dy);
        for (final p in t.skip(1)) {
          linea.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(
          linea,
          Paint()
            ..color = s.colore
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
        if (t.length == 1) canvas.drawCircle(t.first, 3, Paint()..color = s.colore);
      }
    }
    final i = indice;
    if (i != null) {
      canvas.drawLine(
        Offset(x(i), righe.last),
        Offset(x(i), fondo),
        Paint()
          ..color = croce.withValues(alpha: 0.6)
          ..strokeWidth = 1,
      );
      for (final s in serie) {
        final v = i < s.valori.length ? s.valori[i] : null;
        if (v == null) continue;
        final c = Offset(x(i), y(v));
        canvas.drawCircle(c, 6, Paint()..color = superficie);
        canvas.drawCircle(c, 4, Paint()..color = s.colore);
      }
    }
  }

  @override
  bool shouldRepaint(_PittoreLinee old) =>
      old.serie != serie ||
      old.fascia != fascia ||
      old.indice != indice ||
      old.righe.length != righe.length ||
      old.griglia != griglia;
}
