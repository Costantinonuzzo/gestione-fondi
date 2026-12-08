import 'package:material_ui/material_ui.dart';

import 'archivio.dart';
import 'sincronizzazione.dart';

/// Rende disponibili archivio locale e sincronizzazione a tutte le schermate.
class Servizi extends InheritedWidget {
  const Servizi({super.key, required this.archivio, required this.sinc, required super.child});

  final Archivio archivio;
  final Sincronizzazione sinc;

  static Servizi of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<Servizi>();
    assert(s != null, 'Servizi non trovato nell\'albero dei widget');
    return s!;
  }

  static Servizi? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Servizi>();

  @override
  bool updateShouldNotify(Servizi oldWidget) =>
      archivio != oldWidget.archivio || sinc != oldWidget.sinc;
}
