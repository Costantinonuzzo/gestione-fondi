import 'package:material_ui/material_ui.dart';

import 'aggiornamenti.dart';
import 'archivio.dart';
import 'accessibilita.dart';
import 'aspetto.dart';
import 'avvisi.dart';
import 'banca.dart';
import 'blocco.dart';
import 'lettura_scontrini.dart';
import 'notifiche.dart';
import 'scontrini.dart';
import 'segnalazioni.dart';
import 'sincronizzazione.dart';

/// Rende disponibili archivio locale e sincronizzazione a tutte le schermate.
class Servizi extends InheritedWidget {
  const Servizi({
    super.key,
    required this.archivio,
    required this.sinc,
    this.promemoria,
    this.avvisi,
    this.banca,
    this.scontrini,
    this.segnalazioni,
    this.blocco,
    this.aggiornamenti,
    this.lettore,
    this.aspetto,
    this.accessibilita,
    required super.child,
  });

  final Archivio archivio;
  final Sincronizzazione sinc;

  /// Avvisi delle scadenze; assente dove le notifiche non ci sono (es. nei test).
  final GestorePromemoria? promemoria;

  /// Avvisi su movimenti e budget; assente dove le notifiche non ci sono.
  final GestoreAvvisi? avvisi;

  /// Movimenti dalla banca (PSD2); assente nei test che non lo usano.
  final SincronizzatoreBanca? banca;

  /// Foto degli scontrini; assente nei test che non le usano.
  final ArchivioScontrini? scontrini;

  /// Segnalazioni di problemi; assente nei test che non le usano.
  final ArchivioSegnalazioni? segnalazioni;

  /// Blocco con PIN o impronta; assente nei test che non lo usano.
  final GestoreBlocco? blocco;

  /// Controllo delle versioni nuove; assente nei test che non lo usano.
  final ControlloAggiornamenti? aggiornamenti;

  /// Lettura degli scontrini con la fotocamera; solo sul telefono.
  final LettoreScontrini? lettore;

  /// Tema chiaro o scuro scelto in Profilo; senza, segue il sistema.
  final Aspetto? aspetto;

  /// Dimensione del testo e contrasto scelti in Profilo; senza, quelli del sistema.
  final Accessibilita? accessibilita;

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
      avvisi != oldWidget.avvisi ||
      banca != oldWidget.banca ||
      scontrini != oldWidget.scontrini ||
      blocco != oldWidget.blocco ||
      aggiornamenti != oldWidget.aggiornamenti ||
      lettore != oldWidget.lettore ||
      aspetto != oldWidget.aspetto ||
      accessibilita != oldWidget.accessibilita;
}
