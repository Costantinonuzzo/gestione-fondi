import 'package:material_ui/material_ui.dart';

import 'archivio.dart';
import 'banca.dart';
import 'notifiche.dart';
import 'scontrini.dart';
import 'sincronizzazione.dart';

/// Rende disponibili archivio locale e sincronizzazione a tutte le schermate.
class Servizi extends InheritedWidget {
  const Servizi({
    super.key,
    required this.archivio,
    required this.sinc,
    this.promemoria,
    this.banca,
    this.scontrini,
    required super.child,
  });

  final Archivio archivio;
  final Sincronizzazione sinc;

  /// Avvisi delle scadenze; assente dove le notifiche non ci sono (es. nei test).
  final GestorePromemoria? promemoria;

  /// Movimenti dalla banca (PSD2); assente nei test che non lo usano.
  final SincronizzatoreBanca? banca;

  /// Foto degli scontrini; assente nei test che non le usano.
  final ArchivioScontrini? scontrini;

  static Servizi of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<Servizi>();
    assert(s != null, 'Servizi non trovato nell\'albero dei widget');
    return s!;
  }

  static Servizi? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<Servizi>();

  @override
  bool updateShouldNotify(Servizi oldWidget) =>
      archivio != oldWidget.archivio ||
      sinc != oldWidget.sinc ||
      promemoria != oldWidget.promemoria ||
      banca != oldWidget.banca ||
      scontrini != oldWidget.scontrini;
}
