import 'dart:async';

/// Una lettura del database fatta una volta sola e condivisa da tutte le
/// schermate che la stanno guardando nello stesso momento.
///
/// Prima ogni riquadro apriva la sua lettura osservata degli stessi dati (le
/// categorie, ad esempio, da 25 punti diversi): a ogni modifica il database le
/// rifaceva tutte. Ora la prima schermata che ascolta apre la lettura, le
/// altre ricevono subito l'ultimo valore gia' letto e poi gli aggiornamenti;
/// quando l'ultima smette di ascoltare la lettura si chiude, e la volta dopo
/// si riparte dal database (niente valori vecchi tenuti da parte).
class FlussoCondiviso<T> {
  FlussoCondiviso(this._crea);

  final Stream<T> Function() _crea;
  final _ascolti = <StreamController<T>>{};
  StreamSubscription<T>? _fonte;
  bool _haValore = false;
  T? _ultimo;

  /// Quanti stanno ascoltando ora (per i test).
  int get ascolti => _ascolti.length;

  /// Un flusso nuovo per chi ascolta: l'ultimo valore (se c'e') e poi i cambi.
  Stream<T> get flusso {
    late final StreamController<T> uscita;
    uscita = StreamController<T>(
      onListen: () {
        _ascolti.add(uscita);
        if (_haValore) uscita.add(_ultimo as T);
        _fonte ??= _crea().listen(_nuovo, onError: _errore);
      },
      onCancel: () {
        _ascolti.remove(uscita);
        if (_ascolti.isNotEmpty) return null;
        final fonte = _fonte;
        _fonte = null;
        _haValore = false;
        _ultimo = null;
        return fonte?.cancel();
      },
    );
    return uscita.stream;
  }

  void _nuovo(T valore) {
    _ultimo = valore;
    _haValore = true;
    for (final a in [..._ascolti]) {
      a.add(valore);
    }
  }

  void _errore(Object e, StackTrace s) {
    for (final a in [..._ascolti]) {
      a.addError(e, s);
    }
  }
}

/// Come [FlussoCondiviso], uno per ogni chiave (es. il mese): la voce di una
/// chiave sparisce quando nessuno la ascolta piu'.
class FlussiCondivisi<K, T> {
  FlussiCondivisi(this._crea);

  final Stream<T> Function(K chiave) _crea;
  final _flussi = <K, FlussoCondiviso<T>>{};

  /// Le chiavi lette in questo momento (per i test).
  Iterable<K> get chiavi => _flussi.keys;

  Stream<T> flusso(K chiave) {
    late final StreamController<T> uscita;
    StreamSubscription<T>? dentro;
    uscita = StreamController<T>(
      onListen: () {
        final condiviso = _flussi.putIfAbsent(chiave, () => FlussoCondiviso(() => _crea(chiave)));
        dentro = condiviso.flusso.listen(uscita.add, onError: uscita.addError);
      },
      onCancel: () async {
        await dentro?.cancel();
        if (_flussi[chiave]?.ascolti == 0) _flussi.remove(chiave);
      },
    );
    return uscita.stream;
  }
}
