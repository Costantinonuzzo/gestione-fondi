import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../dati/servizi.dart';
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ascolto != null) return;
    final sinc = Servizi.of(context).sinc;
    _ascolto = sinc.auth.onAuthStateChange.listen((stato) {
      final id = stato.session?.user.id;
      if (id != null && id != _utenteCollegato) {
        _utenteCollegato = id;
        unawaited(sinc.collega());
      }
      if (id == null) _utenteCollegato = null;
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ascolto?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sinc = Servizi.of(context).sinc;
    return sinc.utenteId == null ? const Accesso() : const Guscio();
  }
}
