import 'dart:async';
import 'dart:math' as math;

import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../comune/fab.dart';
import '../comune/formati.dart';
import '../comune/grafici.dart';
import '../comune/sezione.dart';
import '../dati/flusso.dart';
import '../dati/servizi.dart';
import 'dettaglio_movimento.dart';

final _formatoMese = DateFormat('MMMM yyyy', 'it_IT');
final _formatoGiorno = DateFormat('EEEE d MMMM', 'it_IT');

String _maiuscola(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

class _Selettore extends StatelessWidget {
  const _Selettore({required this.titolo, required this.indietro, required this.avanti});
  final String titolo;
  final VoidCallback indietro;
  final VoidCallback? avanti;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(onPressed: indietro, icon: const Icon(Icons.chevron_left), tooltip: 'Precedente'),
      Text(titolo, style: Theme.of(context).textTheme.titleMedium),
      IconButton(onPressed: avanti, icon: const Icon(Icons.chevron_right), tooltip: 'Successivo'),
    ],
  );
}

// ---------------------------------------------------------------------------
// Flusso
// ---------------------------------------------------------------------------

/// Da dove arrivano e dove vanno i soldi, in un mese o in un anno.
class TabFlusso extends StatefulWidget {
  const TabFlusso({super.key, required this.oggi});
  final DateTime oggi;

  @override
  State<TabFlusso> createState() => _TabFlussoState();
}

class _TabFlussoState extends State<TabFlusso> with AutomaticKeepAliveClientMixin {
  late DateTime _mese = DateTime(widget.oggi.year, widget.oggi.month);
  bool _anno = false;
  Stream<FlussoSoldi>? _dati;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= _leggi();
  }

  Stream<FlussoSoldi> _leggi() {
    final archivio = Servizi.of(context).archivio;
    return _anno
        ? archivio.flusso(da: DateTime(_mese.year), a: DateTime(_mese.year + 1))
        : archivio.flusso(da: _mese, a: DateTime(_mese.year, _mese.month + 1));
  }

  void _cambia(VoidCallback f) => setState(() {
    f();
    _dati = _leggi();
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final testo = Theme.of(context).textTheme;
    final ultimo = DateTime(widget.oggi.year, widget.oggi.month);
    final avanti = _anno ? _mese.year < ultimo.year : _mese.isBefore(ultimo);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SceltaSezione(padding: EdgeInsets.only(bottom: 8)),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Mese')),
                ButtonSegment(value: true, label: Text('Anno')),
              ],
              selected: {_anno},
              onSelectionChanged: (v) => _cambia(() => _anno = v.first),
            ),
            _Selettore(
              titolo: _anno ? '${_mese.year}' : _maiuscola(_formatoMese.format(_mese)),
              indietro: () => _cambia(
                () => _mese = _anno ? DateTime(_mese.year - 1, 12) : DateTime(_mese.year, _mese.month - 1),
              ),
              avanti: avanti
                  ? () => _cambia(() {
                      final dopo = _anno
                          ? DateTime(_mese.year + 1, 1)
                          : DateTime(_mese.year, _mese.month + 1);
                      _mese = dopo.isAfter(ultimo) ? ultimo : dopo;
                    })
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        StreamBuilder<FlussoSoldi>(
          stream: _dati,
          builder: (context, s) {
            final f = s.data;
            if (f == null) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (f.vuoto) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Nessuna entrata o spesa in questo periodo.', textAlign: TextAlign.center),
              );
            }
            final entrate = f.ingressi.where((n) => n.tipo == TipoNodo.entrata).fold(0, (t, n) => t + n.cent);
            final rimasto = f.uscite.where((n) => n.tipo == TipoNodo.rimasto).fold(0, (t, n) => t + n.cent);
            final risparmi = f.ingressi
                .where((n) => n.tipo == TipoNodo.daiRisparmi)
                .fold(0, (t, n) => t + n.cent);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Card(
                  child: Padding(padding: const EdgeInsets.fromLTRB(12, 16, 12, 16), child: GraficoFlusso(f)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                  child: Text(
                    [
                      'Sono entrati ${euro(entrate)}.',
                      if (rimasto > 0) 'Ne sono rimasti ${euro(rimasto)} non spesi.',
                      if (risparmi > 0) 'Hai usato ${euro(risparmi)} dei risparmi per coprire le spese.',
                    ].join(' '),
                    style: testo.bodyMedium,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                  child: Text(
                    'A sinistra le entrate, a destra le spese per macro-categoria. I trasferimenti tra i tuoi '
                    'conti non contano; "Messo da parte" sono i versamenti nei risparmi.',
                    style: testo.bodySmall,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Diagramma a nastri: entrate a sinistra, un nodo centrale, spese a destra.
/// Lo spessore di ogni nastro e' proporzionale all'importo.
class GraficoFlusso extends StatelessWidget {
  const GraficoFlusso(this.flusso, {super.key});
  final FlussoSoldi flusso;

  @override
  Widget build(BuildContext context) {
    final colori = ColoriGrafici.of(context);
    final schema = Theme.of(context).colorScheme;
    final testo = Theme.of(context).textTheme;
    Color colore(TipoNodo t) => switch (t) {
      TipoNodo.entrata || TipoNodo.accantonato || TipoNodo.rimasto => colori.serie1,
      TipoNodo.spesa => colori.serie2,
      TipoNodo.daiRisparmi => schema.outline,
    };
    final righe = math.max(flusso.ingressi.length, flusso.uscite.length);
    final descrizione = [
      'Entrate: ${flusso.ingressi.map((n) => '${n.nome} ${euro(n.cent)}').join(', ')}.',
      'Uscite: ${flusso.uscite.map((n) => '${n.nome} ${euro(n.cent)}').join(', ')}.',
    ].join(' ');
    return Semantics(
      label: descrizione,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, vincoli) {
            final altezza = math.max(240.0, righe * 44.0);
            return SizedBox(
              height: altezza + 24,
              width: vincoli.maxWidth,
              child: CustomPaint(
                painter: _PittoreFlusso(
                  flusso,
                  colore: colore,
                  nodoCentrale: schema.onSurfaceVariant,
                  stileNome: testo.bodySmall!.copyWith(color: schema.onSurface),
                  stileImporto: testo.labelMedium!.copyWith(
                    color: schema.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                  stileTotale: testo.labelSmall!.copyWith(color: schema.onSurfaceVariant),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PittoreFlusso extends CustomPainter {
  _PittoreFlusso(
    this.f, {
    required this.colore,
    required this.nodoCentrale,
    required this.stileNome,
    required this.stileImporto,
    required this.stileTotale,
  });

  final FlussoSoldi f;
  final Color Function(TipoNodo) colore;
  final Color nodoCentrale;
  final TextStyle stileNome;
  final TextStyle stileImporto;
  final TextStyle stileTotale;

  static const _nodo = 10.0;
  static const _gap = 8.0;
  static const _sopra = 24.0;

  @override
  void paint(Canvas canvas, Size size) {
    final totale = f.totaleCent;
    if (totale <= 0) return;
    final etichette = math.min(150.0, math.max(84.0, size.width * 0.28));
    final xSinistra = etichette;
    final xDestra = size.width - etichette - _nodo;
    final xCentro = size.width / 2 - _nodo / 2;
    final altezza = size.height - _sopra;
    // ogni nodo occupa almeno lo spazio della sua etichetta (nome + importo)
    final campione = _testo('Ag', stileNome, 100).height + _testo('0', stileImporto, 100).height + 4;
    double occupato(List<NodoFlusso> nodi, double scala) =>
        nodi.fold(0.0, (t, n) => t + math.max(n.cent * scala + _gap, campione)) - _gap;
    double scalaPer(List<NodoFlusso> nodi) {
      var basso = 0.0, alto = altezza / totale;
      if (occupato(nodi, alto) <= altezza) return alto;
      for (var i = 0; i < 40; i++) {
        final m = (basso + alto) / 2;
        if (occupato(nodi, m) <= altezza) {
          basso = m;
        } else {
          alto = m;
        }
      }
      return basso;
    }

    final scala = math.min(scalaPer(f.ingressi), scalaPer(f.uscite));

    // colonne: posizione verticale di ogni nodo, centrato nel suo spazio
    List<(double, double)> colonna(List<NodoFlusso> nodi) {
      var y = _sopra + (altezza - occupato(nodi, scala)) / 2;
      return [
        for (final n in nodi)
          () {
            final h = n.cent * scala;
            final posto = math.max(h + _gap, campione);
            final inizio = y + (posto - _gap - h) / 2;
            y += posto;
            return (inizio, inizio + h);
          }(),
      ];
    }

    final sinistra = colonna(f.ingressi);
    final destra = colonna(f.uscite);
    final hCentro = totale * scala;
    final yCentro = _sopra + (altezza - hCentro) / 2;

    void nastro(double x0, double a0, double b0, double x1, double a1, double b1, Color c) {
      final m = (x0 + x1) / 2;
      final p = Path()
        ..moveTo(x0, a0)
        ..cubicTo(m, a0, m, a1, x1, a1)
        ..lineTo(x1, b1)
        ..cubicTo(m, b1, m, b0, x0, b0)
        ..close();
      canvas.drawPath(p, Paint()..color = c.withValues(alpha: 0.28));
    }

    void barra(double x, double a, double b, Color c) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, a, x + _nodo, math.max(b, a + 1.5)),
          const Radius.circular(2),
        ),
        Paint()..color = c,
      );
    }

    var c = yCentro;
    for (var i = 0; i < f.ingressi.length; i++) {
      final (a, b) = sinistra[i];
      final h = b - a;
      nastro(xSinistra + _nodo, a, b, xCentro, c, c + h, colore(f.ingressi[i].tipo));
      c += h;
    }
    c = yCentro;
    for (var i = 0; i < f.uscite.length; i++) {
      final (a, b) = destra[i];
      final h = b - a;
      nastro(xCentro + _nodo, c, c + h, xDestra, a, b, colore(f.uscite[i].tipo));
      c += h;
    }
    for (var i = 0; i < f.ingressi.length; i++) {
      barra(xSinistra, sinistra[i].$1, sinistra[i].$2, colore(f.ingressi[i].tipo));
    }
    for (var i = 0; i < f.uscite.length; i++) {
      barra(xDestra, destra[i].$1, destra[i].$2, colore(f.uscite[i].tipo));
    }
    barra(xCentro, yCentro, yCentro + hCentro, nodoCentrale);

    final totaleTesto = _testo('Totale ${euro(totale)}', stileTotale, size.width);
    totaleTesto.paint(canvas, Offset(size.width / 2 - totaleTesto.width / 2, 0));

    _etichette(
      canvas,
      f.ingressi,
      sinistra,
      x: etichette - 6,
      larghezza: etichette - 6,
      aSinistra: true,
      fondo: size.height,
    );
    final xTesto = xDestra + _nodo + 6;
    _etichette(
      canvas,
      f.uscite,
      destra,
      x: xTesto,
      larghezza: size.width - xTesto,
      aSinistra: false,
      fondo: size.height,
    );
  }

  TextPainter _testo(String s, TextStyle stile, double larghezza, {TextAlign allinea = TextAlign.left}) =>
      TextPainter(
        text: TextSpan(text: s, style: stile),
        textDirection: TextDirection.ltr,
        textAlign: allinea,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: larghezza);

  /// Nome e importo accanto a ogni nodo, spostati quanto basta per non sovrapporsi.
  void _etichette(
    Canvas canvas,
    List<NodoFlusso> nodi,
    List<(double, double)> pos, {
    required double x,
    required double larghezza,
    required bool aSinistra,
    required double fondo,
  }) {
    final testi = [
      for (final n in nodi)
        (_testo(n.nome, stileNome, larghezza), _testo(euro(n.cent), stileImporto, larghezza)),
    ];
    final altezze = [for (final (a, b) in testi) a.height + b.height];
    final y = [for (var i = 0; i < nodi.length; i++) (pos[i].$1 + pos[i].$2) / 2 - altezze[i] / 2];
    for (var i = 1; i < y.length; i++) {
      y[i] = math.max(y[i], y[i - 1] + altezze[i - 1] + 2);
    }
    if (y.isNotEmpty && y.last + altezze.last > fondo) {
      y[y.length - 1] = fondo - altezze.last;
      for (var i = y.length - 2; i >= 0; i--) {
        y[i] = math.min(y[i], y[i + 1] - altezze[i] - 2);
      }
    }
    for (var i = 0; i < testi.length; i++) {
      final (nome, importo) = testi[i];
      nome.paint(canvas, Offset(aSinistra ? x - nome.width : x, y[i]));
      importo.paint(canvas, Offset(aSinistra ? x - importo.width : x, y[i] + nome.height));
    }
  }

  @override
  bool shouldRepaint(_PittoreFlusso old) => old.f != f || old.stileNome != stileNome;
}

// ---------------------------------------------------------------------------
// Calendario
// ---------------------------------------------------------------------------

/// Calendario del mese con i giorni colorati per quanto si e' speso.
class TabCalendario extends StatefulWidget {
  const TabCalendario({super.key, required this.oggi});
  final DateTime oggi;

  @override
  State<TabCalendario> createState() => _TabCalendarioState();
}

class _TabCalendarioState extends State<TabCalendario> with AutomaticKeepAliveClientMixin {
  late DateTime _mese = DateTime(widget.oggi.year, widget.oggi.month);
  bool _senzaFisse = false;
  Stream<CalendarioSpese>? _dati;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dati ??= _leggi();
  }

  Stream<CalendarioSpese> _leggi() => Servizi.of(context).archivio.calendario(_mese, senzaFisse: _senzaFisse);

  void _cambia(VoidCallback f) => setState(() {
    f();
    _dati = _leggi();
  });

  Future<void> _apriGiorno(GiornoSpese g) async {
    final archivio = Servizi.of(context).archivio;
    final spese = await archivio.speseDelGiorno(g.giorno, senzaFisse: _senzaFisse);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (context) {
        final testo = Theme.of(context).textTheme;
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text(_maiuscola(_formatoGiorno.format(g.giorno)), style: testo.titleLarge),
              Text('Speso ${euro(g.spesoCent)}', style: testo.bodyMedium),
              const SizedBox(height: 8),
              if (spese.isEmpty) const Text('Nessuna spesa.'),
              for (final s in spese)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.descrizione.isEmpty ? '(senza descrizione)' : s.descrizione),
                  subtitle: Text([s.categoria ?? 'Da categorizzare', if (s.fissa) 'spesa fissa'].join(' · ')),
                  trailing: Text(euro(s.importoCent), style: testo.titleSmall),
                  onTap: () async {
                    final m = await archivio.movimento(s.id);
                    final albero = await archivio.categorie().first;
                    if (m == null || !context.mounted) return;
                    await apriMovimento(context, m, albero);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final testo = Theme.of(context).textTheme;
    final ultimo = DateTime(widget.oggi.year, widget.oggi.month);
    // sul telefono la pagina ha margini stretti, cosi' le caselle del calendario
    // arrivano a 48 punti; il resto rientra di 10 punti come nelle altre pagine
    final stretto = schermoStretto(context);
    final lato = stretto ? 6.0 : 16.0;
    final interno = EdgeInsets.symmetric(horizontal: stretto ? 10 : 0);
    return ListView(
      padding: EdgeInsets.fromLTRB(lato, 16, lato, 16),
      children: [
        SceltaSezione(padding: interno.copyWith(bottom: 8)),
        Padding(
          padding: interno,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              _Selettore(
                titolo: _maiuscola(_formatoMese.format(_mese)),
                indietro: () => _cambia(() => _mese = DateTime(_mese.year, _mese.month - 1)),
                avanti: _mese.isBefore(ultimo)
                    ? () => _cambia(() => _mese = DateTime(_mese.year, _mese.month + 1))
                    : null,
              ),
              FilterChip(
                label: const Text('Senza spese fisse'),
                tooltip: 'Togli affitto, bollette e le altre scadenze per vedere le spese di tutti i giorni',
                selected: _senzaFisse,
                onSelected: (v) => _cambia(() => _senzaFisse = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        StreamBuilder<CalendarioSpese>(
          stream: _dati,
          builder: (context, s) {
            final c = s.data;
            if (c == null) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final caro = c.piuCaro;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: interno,
                      child: Text(
                        [
                          'Speso ${euro(c.totaleCent)} in ${c.giorniConSpese} giorni.',
                          '${c.giorniSenzaSpese(widget.oggi)} giorni senza spese.',
                          if (caro != null) 'Il più caro: ${caro.giorno.day} (${euro(caro.spesoCent)}).',
                        ].join(' '),
                        style: testo.bodyMedium,
                      ),
                    ),
                    const SizedBox(height: 12),
                    GrigliaCalendario(c, oggi: widget.oggi, onTap: _apriGiorno),
                    const SizedBox(height: 12),
                    Padding(padding: interno, child: const LegendaCalendario()),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

const _giorniSettimana = ['L', 'M', 'M', 'G', 'V', 'S', 'D'];

/// Colore della casella: un solo tono, dal piu' chiaro al piu' scuro.
/// Rapporto di contrasto WCAG tra due colori.
double _contrasto(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

Color _coloreLivello(BuildContext context, int livello) {
  final schema = Theme.of(context).colorScheme;
  if (livello == 0) return schema.surfaceContainerHighest;
  final base = ColoriGrafici.of(context).serie2;
  final scuro = Theme.of(context).brightness == Brightness.dark;
  const chiari = [0.25, 0.45, 0.68, 1.0];
  return Color.alphaBlend(
    base.withValues(alpha: chiari[livello - 1] * (scuro ? 0.9 : 1)),
    schema.surfaceContainerHighest,
  );
}

class GrigliaCalendario extends StatelessWidget {
  const GrigliaCalendario(this.c, {super.key, required this.oggi, required this.onTap});
  final CalendarioSpese c;
  final DateTime oggi;
  final void Function(GiornoSpese) onTap;

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    final schema = Theme.of(context).colorScheme;
    final o = DateTime(oggi.year, oggi.month, oggi.day);
    final caselle = <Widget>[
      for (var i = 0; i < c.vuotePrima; i++) const SizedBox.shrink(),
      for (final g in c.giorni)
        () {
          final futuro = g.giorno.isAfter(o);
          final sfondo = _coloreLivello(context, g.livello);
          // il testo e' bianco solo se sullo sfondo si legge meglio del colore normale
          // (sull'arancione pieno il bianco arriva a 2,9:1, il testo scuro a 5,8:1)
          final colTesto = _contrasto(Colors.white, sfondo) > _contrasto(schema.onSurface, sfondo)
              ? Colors.white
              : schema.onSurface;
          return Tooltip(
            message: g.spesoCent == 0
                ? '${g.giorno.day}: nessuna spesa'
                : '${g.giorno.day}: ${euro(g.spesoCent)} (${g.movimenti} movimenti)',
            child: Material(
              color: futuro ? Colors.transparent : sfondo,
              borderRadius: BorderRadius.circular(6),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: futuro ? null : () => onTap(g),
                child: Container(
                  decoration: g.giorno == o
                      ? BoxDecoration(
                          border: Border.all(color: schema.primary, width: 2),
                          borderRadius: BorderRadius.circular(6),
                        )
                      : null,
                  padding: const EdgeInsets.all(4),
                  // col testo grande le due righe si rimpiccioliscono invece di uscire dalla casella
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.topLeft,
                          child: Text(
                            '${g.giorno.day}',
                            style: testo.labelSmall?.copyWith(
                              color: futuro ? schema.onSurfaceVariant : colTesto,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (g.spesoCent > 0)
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.bottomLeft,
                            child: Text(
                              euroCompatto(g.spesoCent),
                              style: testo.labelSmall?.copyWith(color: colTesto),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }(),
    ];
    // sul telefono le caselle stanno piu' vicine, cosi' arrivano a 48 punti
    // (la pagina stringe i margini apposta)
    return LayoutBuilder(
      builder: (context, vincoli) {
        final spazio = vincoli.maxWidth < 7 * 48 + 6 * 4 ? 2.0 : 4.0;
        return Column(
          children: [
            Row(
              children: [
                for (final g in _giorniSettimana)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        g,
                        textAlign: TextAlign.center,
                        style: testo.labelSmall?.copyWith(color: schema.onSurfaceVariant),
                      ),
                    ),
                  ),
              ],
            ),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: spazio,
              crossAxisSpacing: spazio,
              children: caselle,
            ),
          ],
        );
      },
    );
  }
}

class LegendaCalendario extends StatelessWidget {
  const LegendaCalendario({super.key});

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Row(
      children: [
        Text('Meno', style: testo.labelSmall),
        const SizedBox(width: 6),
        for (var l = 0; l <= 4; l++)
          Padding(
            padding: const EdgeInsets.only(right: 3),
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: _coloreLivello(context, l),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        const SizedBox(width: 3),
        Text('Più', style: testo.labelSmall),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Tocca un giorno per vedere le spese',
            style: testo.labelSmall,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
