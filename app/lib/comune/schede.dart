import 'package:material_ui/material_ui.dart';

/// Barra delle schede che scorre di lato. Quando ce ne sono altre fuori dallo
/// schermo (sul telefono non stanno tutte), il bordo sfuma e compare una
/// freccina: cosi' si capisce che si puo' scorrere.
class BarraSchede extends StatefulWidget implements PreferredSizeWidget {
  const BarraSchede({super.key, required this.schede, this.spazio});
  final List<Widget> schede;

  /// Spazio ai lati di ogni scheda, se diverso da quello del tema (con poche
  /// schede corte, un po' meno spazio le fa stare tutte sul telefono).
  final EdgeInsetsGeometry? spazio;

  @override
  Size get preferredSize => const Size.fromHeight(kTextTabBarHeight);

  @override
  State<BarraSchede> createState() => _BarraSchedeState();
}

class _BarraSchedeState extends State<BarraSchede> {
  bool _altrePrima = false;
  bool _altreDopo = false;

  bool _aggiorna(ScrollMetrics m) {
    if (m.axis != Axis.horizontal || !m.hasContentDimensions) return false;
    final prima = m.extentBefore > 2;
    final dopo = m.extentAfter > 2;
    if (prima != _altrePrima || dopo != _altreDopo) {
      setState(() {
        _altrePrima = prima;
        _altreDopo = dopo;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final schema = Theme.of(context).colorScheme;
    final fondo = schema.surface;
    Widget sfumatura({required bool aDestra}) => Positioned(
      top: 0,
      bottom: 0,
      left: aDestra ? null : 0,
      right: aDestra ? 0 : null,
      child: IgnorePointer(
        child: Container(
          width: 44,
          alignment: aDestra ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: aDestra ? Alignment.centerLeft : Alignment.centerRight,
              end: aDestra ? Alignment.centerRight : Alignment.centerLeft,
              colors: [fondo.withValues(alpha: 0), fondo, fondo],
            ),
          ),
          child: Icon(
            aDestra ? Icons.chevron_right : Icons.chevron_left,
            size: 20,
            color: schema.onSurfaceVariant,
          ),
        ),
      ),
    );
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _aggiorna(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _aggiorna(n.metrics),
        child: Stack(
          children: [
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              labelPadding: widget.spazio,
              tabs: widget.schede,
            ),
            if (_altrePrima) sfumatura(aDestra: false),
            if (_altreDopo) sfumatura(aDestra: true),
          ],
        ),
      ),
    );
  }
}
