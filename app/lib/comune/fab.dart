import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

/// Sotto questa larghezza (in punti) lo schermo e' quello di un telefono.
const larghezzaTelefono = 600.0;

/// Vero sul telefono: una colonna sola, barra in basso, bottoni compatti,
/// dialoghi a tutto schermo.
bool schermoStretto(BuildContext context) => MediaQuery.sizeOf(context).width < larghezzaTelefono;

/// Il bottone "nuovo" di una pagina. Con la scritta su PC e tablet; sul
/// telefono solo l'icona (la scritta resta come suggerimento), perche' il
/// bottone largo copriva mezza riga dell'elenco.
class BottoneNuovo extends StatelessWidget {
  const BottoneNuovo({
    super.key,
    required this.testo,
    required this.onPressed,
    this.icona = Icons.add,
    this.heroTag,
  });
  final String testo;
  final VoidCallback? onPressed;
  final IconData icona;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    if (schermoStretto(context)) {
      return FloatingActionButton(heroTag: heroTag, tooltip: testo, onPressed: onPressed, child: Icon(icona));
    }
    return FloatingActionButton.extended(
      heroTag: heroTag,
      onPressed: onPressed,
      icon: Icon(icona),
      label: Text(testo),
    );
  }
}

/// Nasconde il bottone "nuovo" mentre si scorre verso il basso e lo rimostra
/// appena si risale o si arriva in fondo, cosi' non copre le ultime righe.
///
/// Avvolge la Scaffold: [builder] riceve se in questo momento il bottone va
/// nascosto, e lo passa a `floatingActionButton`.
class NascondiScorrendo extends StatefulWidget {
  const NascondiScorrendo({super.key, required this.builder});
  final Widget Function(BuildContext context, bool nascosto) builder;

  @override
  State<NascondiScorrendo> createState() => _NascondiScorrendoState();
}

class _NascondiScorrendoState extends State<NascondiScorrendo> {
  bool _nascosto = false;

  bool _scorrimento(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final m = n.metrics;
    final vicinoAiBordi = m.extentAfter < 8 || m.extentBefore < 8;
    final nascondi = switch (n.direction) {
      ScrollDirection.reverse => !vicinoAiBordi,
      ScrollDirection.forward => false,
      ScrollDirection.idle => _nascosto && !vicinoAiBordi,
    };
    if (nascondi != _nascosto) setState(() => _nascosto = nascondi);
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<UserScrollNotification>(
    onNotification: _scorrimento,
    child: widget.builder(context, _nascosto),
  );
}
