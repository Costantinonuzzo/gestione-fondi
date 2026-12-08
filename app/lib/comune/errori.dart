import 'package:supabase_flutter/supabase_flutter.dart';

/// Testo leggibile per gli errori di rete e del server.
String messaggioErrore(Object e) {
  if (e is PostgrestException) {
    // i messaggi delle nostre funzioni SQL sono gia' in italiano
    if (e.code == 'P0001') return e.message;
    if (e.code == '42501') return 'Operazione non permessa.';
    return e.message;
  }
  if (e is AuthException) return e.message;
  final t = e.toString();
  if (t.contains('SocketException') || t.contains('ClientException') || t.contains('Failed host lookup')) {
    return 'Nessuna connessione: riprova quando sei online.';
  }
  return t.replaceFirst('Exception: ', '');
}
