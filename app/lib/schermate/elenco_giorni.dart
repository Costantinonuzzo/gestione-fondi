import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../comune/formati.dart';
import '../dati/archivio.dart';

/// Elenco dei movimenti diviso per giorno. Ogni giorno ha un titoletto piccolo
/// con la data e il totale; quello del giorno in cima resta fermo in alto
/// mentre l'elenco scorre sotto.
///
/// L'elenco resta pigro (costruisce solo le righe che si vedono, anche con
/// anni di movimenti): il titoletto fermo si ricava dalle righe costruite,
/// guardando quale sta sul bordo in alto.
class ElencoAGiorni extends StatefulWidget {
  const ElencoAGiorni({super.key, required this.sopra, required this.voci, required this.riga});

  /// Quello che sta prima dei movimenti (strisce, pastiglie dei filtri, totali).
  final List<Widget> sopra;

  /// I movimenti, gia' in ordine di data (dal piu' recente).
  final List<VoceMovimento> voci;
  final Widget Function(VoceMovimento m) riga;

  @override
  State<ElencoAGiorni> createState() => _ElencoAGiorniState();
}

/// Un giorno: la data e il totale dei movimenti (i giroconti non contano).
class _Giorno {
  _Giorno(this.data, this.totaleCent, this.conTotale);
  final DateTime data;
  final int totaleCent;

  /// Il totale si scrive solo con almeno due movimenti (giroconti esclusi):
  /// con uno solo ripeterebbe il suo importo.
  final bool conTotale;
}

/// Una voce dell'elenco: un pezzo di [ElencoAGiorni.sopra], un titoletto o un movimento.
class _Voce {
  _Voce.sopra(Widget w) : sopra = w, giorno = null, m = null;
  _Voce.testata(_Giorno g) : sopra = null, giorno = g, m = null;
  _Voce.riga(VoceMovimento this.m, _Giorno g) : sopra = null, giorno = g;
  final Widget? sopra;
  final _Giorno? giorno;
  final VoceMovimento? m;
  bool get testata => sopra == null && m == null;
}

class _ElencoAGiorniState extends State<ElencoAGiorni> {
  final _lista = GlobalKey();
  final _posti = <_PostoState>{};
  late List<_Voce> _voci;
  _Giorno? _inCima;

  /// Quanto e' alto (circa) il titoletto: se il prossimo arriva in questa
  /// fascia, quello fermo si toglie per non sovrapporsi.
  static const _altezzaTestata = 36.0;

  @override
  void initState() {
    super.initState();
    _voci = _prepara();
  }

  @override
  void didUpdateWidget(ElencoAGiorni vecchio) {
    super.didUpdateWidget(vecchio);
    _voci = _prepara();
    _inCima = null;
  }

  List<_Voce> _prepara() {
    final voci = <_Voce>[for (final w in widget.sopra) _Voce.sopra(w)];
    final elenco = widget.voci;
    var i = 0;
    while (i < elenco.length) {
      final d = elenco[i].data;
      var j = i;
      var totale = 0;
      var contati = 0;
      while (j < elenco.length && DateUtils.isSameDay(elenco[j].data, d)) {
        if (!elenco[j].giroconto) {
          totale += elenco[j].importoCent;
          contati++;
        }
        j++;
      }
      final g = _Giorno(DateTime(d.year, d.month, d.day), totale, contati > 1);
      voci.add(_Voce.testata(g));
      for (var k = i; k < j; k++) {
        voci.add(_Voce.riga(elenco[k], g));
      }
      i = j;
    }
    return voci;
  }

  /// Quale giorno sta sul bordo in alto (null: in cima c'e' ancora la parte sopra,
  /// o il titoletto vero e' gia' li').
  void _aggiorna() {
    if (!mounted) return;
    final lista = _lista.currentContext?.findRenderObject();
    if (lista is! RenderBox || !lista.attached || !lista.hasSize) return;
    final cima = lista.localToGlobal(Offset.zero).dy;
    _Giorno? giorno;
    var testataVicina = false;
    for (final p in _posti) {
      final b = p.context.findRenderObject();
      if (b is! RenderBox || !b.attached || !b.hasSize) continue;
      final y = b.localToGlobal(Offset.zero).dy - cima;
      if (p.widget.testata && y >= 0 && y < _altezzaTestata) testataVicina = true;
      if (y <= 0.5 && y + b.size.height > 0.5) giorno = p.widget.giorno;
    }
    final nuovo = testataVicina ? null : giorno;
    if (!identical(nuovo, _inCima)) setState(() => _inCima = nuovo);
  }

  /// Un controllo gia' chiesto per la fine del fotogramma.
  bool _richiesto = false;

  /// Le posizioni delle righe sono giuste solo dopo l'impaginazione: durante lo
  /// scorrimento sono quelle di prima. Si guarda alla fine del fotogramma.
  void _richiedi() {
    if (_richiesto) return;
    _richiesto = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _richiesto = false;
      _aggiorna();
    });
  }

  @override
  Widget build(BuildContext context) {
    _richiedi();
    final inCima = _inCima;
    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        _richiedi();
        return false;
      },
      child: Stack(
        children: [
          ListView.builder(
            key: _lista,
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: _voci.length,
            itemBuilder: (context, i) {
              final v = _voci[i];
              if (v.sopra case final w?) return w;
              return _Posto(
                registro: this,
                giorno: v.giorno!,
                testata: v.testata,
                child: v.testata ? _Testata(v.giorno!) : widget.riga(v.m!),
              );
            },
          ),
          // la stessa data del titoletto che e' salito: per lo screen reader c'e' gia'
          if (inCima != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ExcludeSemantics(child: _Testata(inCima, ferma: true)),
            ),
        ],
      ),
    );
  }
}

/// Una riga costruita dell'elenco: si segna, cosi' si sa quale sta in cima.
class _Posto extends StatefulWidget {
  const _Posto({required this.registro, required this.giorno, required this.testata, required this.child});
  final _ElencoAGiorniState registro;
  final _Giorno giorno;
  final bool testata;
  final Widget child;

  @override
  State<_Posto> createState() => _PostoState();
}

class _PostoState extends State<_Posto> {
  @override
  void initState() {
    super.initState();
    widget.registro._posti.add(this);
  }

  @override
  void dispose() {
    widget.registro._posti.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Il titoletto di un giorno: "Oggi", "Ieri" o la data, e a destra il totale.
class _Testata extends StatelessWidget {
  const _Testata(this.g, {this.ferma = false});
  final _Giorno g;

  /// Quello fermo in alto: ha lo sfondo della pagina e una linea sotto.
  final bool ferma;

  static final _conAnno = DateFormat('EEEE d MMMM yyyy', 'it_IT');
  static final _senzaAnno = DateFormat('EEEE d MMMM', 'it_IT');

  String _etichetta() {
    final o = DateTime.now();
    final oggi = DateTime(o.year, o.month, o.day);
    final giorni = oggi.difference(g.data).inDays;
    if (giorni == 0) return 'Oggi';
    if (giorni == 1) return 'Ieri';
    final t = (g.data.year == oggi.year ? _senzaAnno : _conAnno).format(g.data);
    return '${t[0].toUpperCase()}${t.substring(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final schema = tema.colorScheme;
    final stile = tema.textTheme.labelLarge?.copyWith(color: schema.onSurfaceVariant, fontWeight: FontWeight.w600);
    final totale = g.totaleCent;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      decoration: ferma
          ? BoxDecoration(
              color: tema.scaffoldBackgroundColor,
              border: Border(bottom: BorderSide(color: schema.outlineVariant.withValues(alpha: 0.6))),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(_etichetta(), style: stile, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          if (g.conTotale)
            Text(
              '${totale > 0 ? '+' : ''}${euro(totale)}',
              style: stile?.copyWith(fontWeight: FontWeight.w500, fontFeatures: const [FontFeature.tabularFigures()]),
              semanticsLabel: 'Totale del giorno ${euro(totale)}',
            ),
        ],
      ),
    );
  }
}
