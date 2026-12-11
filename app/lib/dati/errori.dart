import 'dart:async' show TimeoutException;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'registro.dart' show erroreDiRete;

export 'registro.dart' show erroreDiRete;

/// Che cosa e' andato storto parlando col server: decide il messaggio e cosa
/// ha senso proporre (riprovare, aspettare la rete, accedere di nuovo).
enum TipoErrore {
  /// Internet assente o server irraggiungibile: l'app funziona lo stesso,
  /// le modifiche partono appena torna la rete.
  offline,

  /// La richiesta e' partita ma la risposta non e' arrivata in tempo.
  serverNonRisponde,

  /// Il server ha risposto con un errore suo (5xx, funzione non pubblicata).
  server,

  /// La sessione non vale piu': serve accedere di nuovo.
  sessioneScaduta,

  /// Il server ha rifiutato la richiesta per i dati o i permessi: riprovare
  /// uguale non serve.
  rifiutato,

  altro,
}

const testoOffline = 'Nessuna connessione: riprova quando sei online.';
const testoServerNonRisponde = 'Il server non risponde: riprova tra poco.';
const testoErroreServer = 'Il server ha un problema: riprova tra poco.';
const testoSessioneScaduta = 'La sessione è scaduta: accedi di nuovo.';
const testoTroppeRichieste = 'Troppe richieste: aspetta qualche minuto e riprova.';

/// Quanto aspettare una risposta del server prima di dire che non risponde.
const attesaServer = Duration(seconds: 30);

/// Il tipo di [e].
TipoErrore tipoErrore(Object e) {
  if (e is TimeoutException) return TipoErrore.serverNonRisponde;
  if (e is FunctionsFetchException || e is AuthRetryableFetchException) {
    // la richiesta non e' nemmeno arrivata: dentro c'e' l'errore di rete vero
    final dentro = e is FunctionsFetchException ? e.details : null;
    return erroreDiRete(dentro ?? e) ? TipoErrore.offline : TipoErrore.serverNonRisponde;
  }
  if (e is FunctionException) {
    if (e.status == 401 || e.status == 403) return TipoErrore.sessioneScaduta;
    if (e.status == 404 || e.status >= 500) return TipoErrore.server;
    return TipoErrore.rifiutato;
  }
  if (e is AuthException) {
    final m = e.message.toLowerCase();
    if (m.contains('refresh token') ||
        m.contains('session') && m.contains('missing') ||
        e.statusCode == '401') {
      return TipoErrore.sessioneScaduta;
    }
    return TipoErrore.rifiutato;
  }
  if (e is PostgrestException) {
    if (e.code == 'PGRST301' || e.code == 'PGRST302') return TipoErrore.sessioneScaduta;
    final codice = e.code ?? '';
    if (codice.startsWith('5') || codice.startsWith('PGRST0')) return TipoErrore.server;
    return TipoErrore.rifiutato;
  }
  if (e is StorageException) {
    final s = e.statusCode ?? '';
    if (s == '401' || s == '403') return TipoErrore.sessioneScaduta;
    if (s.startsWith('5')) return TipoErrore.server;
    return TipoErrore.rifiutato;
  }
  if (erroreDiRete(e)) return TipoErrore.offline;
  return TipoErrore.altro;
}

/// Vero se riprovare piu' tardi puo' bastare (rete, server occupato).
bool erroreTemporaneo(Object e) => switch (tipoErrore(e)) {
  TipoErrore.offline || TipoErrore.serverNonRisponde || TipoErrore.server => true,
  _ => false,
};

/// Testo leggibile per gli errori di rete e del server, in italiano.
String messaggioErrore(Object e) {
  switch (tipoErrore(e)) {
    case TipoErrore.offline:
      return testoOffline;
    case TipoErrore.serverNonRisponde:
      return testoServerNonRisponde;
    case TipoErrore.sessioneScaduta:
      return testoSessioneScaduta;
    case TipoErrore.server:
    case TipoErrore.rifiutato:
    case TipoErrore.altro:
      break;
  }
  if (e is FunctionException) {
    final d = e.details;
    // le nostre funzioni rispondono {"errore": "..."} gia' in italiano
    if (d is Map && d['errore'] != null) return '${d['errore']}';
    if (e.status == 404) return 'Questa funzione non è ancora pubblicata sul server.';
    if (e.status == 429) return testoTroppeRichieste;
    if (e.status >= 500) return testoErroreServer;
    return 'Errore del server (${e.status}).';
  }
  if (e is AuthException) return _traduciAuth(e.message);
  if (e is PostgrestException) {
    // i messaggi delle nostre funzioni SQL sono gia' in italiano
    if (e.code == 'P0001') return e.message;
    if (e.code == '42501') return 'Operazione non permessa.';
    if (tipoErrore(e) == TipoErrore.server) return testoErroreServer;
    return e.message;
  }
  if (e is StorageException) {
    if (e.statusCode == '404') return 'Il file non c\'è più sul server.';
    if (tipoErrore(e) == TipoErrore.server) return testoErroreServer;
    return e.message;
  }
  return e.toString().replaceFirst('Exception: ', '');
}

/// I messaggi di Supabase Auth che un utente puo' incontrare.
String _traduciAuth(String messaggio) {
  final m = messaggio.toLowerCase();
  if (m.contains('invalid login')) return 'Email o password non corretti.';
  if (m.contains('email not confirmed')) return 'Conferma prima l\'email dal link che ti abbiamo inviato.';
  if (m.contains('already registered')) return 'Esiste già un account con questa email: accedi.';
  if (m.contains('rate limit') || m.contains('too many') || RegExp(r'\d+ seconds').hasMatch(m)) {
    return testoTroppeRichieste;
  }
  if (m.contains('signups not allowed') || m.contains('signup is disabled')) {
    return 'Le registrazioni sono chiuse per ora.';
  }
  if (m.contains('password')) return 'La password deve avere almeno 8 caratteri.';
  return messaggio;
}
