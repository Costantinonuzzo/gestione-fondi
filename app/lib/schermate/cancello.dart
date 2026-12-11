import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../dati/registro.dart';
import '../dati/servizi.dart';
import '../dati/sincronizzazione.dart';
import '../guscio.dart';
import 'accesso.dart';

/// Mostra l'accesso finche' non c'e' un utente, poi l'app; collega la
/// sincronizzazione una volta per utente.
class Cancello extends StatefulWidget {
  const Cancello({super.key});

  @override
  State<Cancello> createState() => _CancelloState();
}

class _CancelloState extends State<Cancello> {
  StreamSubscription<AuthState>? _ascolto;
  String? _utenteCollegato;
  String? _ultimaEmail;

  /// Tornati all'accesso senza aver premuto Esci: il server non riconosce piu'
  /// la sessione (scaduta, password cambiata altrove, account chiuso).
  bool _sessioneScaduta = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ascolto != null) return;
    final sinc = Servizi.of(context).sinc;
    _ascolto = sinc.auth.onAuthStateChange.listen((stato) {
      final sessione = stato.session;
      final id = sessione?.user.id;
      if (id != null && id != _utenteCollegato) {
        _utenteCollegato = id;
        _ultimaEmail = sessione!.user.email;
        _sessioneScaduta = false;
        unawaited(_collega(sinc));
      }
      if (id == null && _utenteCollegato != null) {
        _sessioneScaduta = !sinc.uscitaVolontaria;
        _utenteCollegato = null;
      }
      if (mounted) setState(() {});
    });
  }

  Future<void> _collega(Sincronizzazione sinc) async {
    try {
      await sinc.collega();
    } catch (e, st) {
      Registro.errore('Collegamento al server non riuscito', e, st);
    }
  }

  @override
  void dispose() {
    _ascolto?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sinc = Servizi.of(context).sinc;
    if (sinc.utenteId != null) return const Guscio();
    if (!_sessioneScaduta) return const Accesso();
    return Accesso(motivo: motivoSessioneScaduta, email: _ultimaEmail);
  }
}

/// Spiegazione mostrata sopra l'accesso quando la sessione non vale piu'.
const motivoSessioneScaduta =
    'La sessione è scaduta: accedi di nuovo per continuare. I dati su questo dispositivo sono al sicuro.';
