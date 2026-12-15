import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Ascolti dei dati per le schermate che non possono usare uno StreamBuilder
/// (riquadri dentro una ListView, piu' letture combinate): ogni ascolto ha un
/// nome, ridisegna la schermata solo se e' ancora aperta e si chiude da solo
/// quando la schermata se ne va. Prima ogni schermata teneva a mano le sue
/// StreamSubscription, i controlli `mounted` e le chiusure in dispose.
mixin Ascolti<W extends StatefulWidget> on State<W> {
  final _ascolti = <Object, StreamSubscription<Object?>>{};

  /// Ascolta il flusso di [crea] una volta sola per [chiave]: le chiamate dopo
  /// (es. a ogni didChangeDependencies) non fanno niente. A ogni valore chiama
  /// [aggiorna] dentro setState.
  void ascolta<T>(Object chiave, Stream<T> Function() crea, void Function(T valore) aggiorna) {
    if (_ascolti.containsKey(chiave)) return;
    _apri(chiave, crea(), aggiorna);
  }

  /// Chiude l'ascolto di [chiave] (se c'e') e ascolta [flusso] al suo posto:
  /// per i dati che dipendono da una scelta della schermata (il mese, il conto).
  void riascolta<T>(Object chiave, Stream<T> flusso, void Function(T valore) aggiorna) {
    unawaited(_ascolti.remove(chiave)?.cancel());
    _apri(chiave, flusso, aggiorna);
  }

  void _apri<T>(Object chiave, Stream<T> flusso, void Function(T valore) aggiorna) {
    _ascolti[chiave] = flusso.listen((valore) {
      if (mounted) setState(() => aggiorna(valore));
    });
  }

  @override
  void dispose() {
    for (final a in _ascolti.values) {
      unawaited(a.cancel());
    }
    _ascolti.clear();
    super.dispose();
  }
}
