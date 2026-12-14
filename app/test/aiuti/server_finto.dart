import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Una richiesta arrivata al server finto.
class RichiestaRicevuta {
  RichiestaRicevuta(this.metodo, this.uri, this.intestazioni, this.corpo);
  final String metodo;
  final Uri uri;
  final Map<String, String> intestazioni;
  final String corpo;

  String get percorso => uri.path;
  Object? get json => corpo.isEmpty ? null : jsonDecode(corpo);
  @override
  String toString() => '$metodo ${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
}

/// Risposta del server finto.
class Risposta {
  const Risposta(this.stato, [this.corpo]);
  final int stato;
  final Object? corpo;
}

/// Un "Supabase" locale su 127.0.0.1: risponde con [gestore] e registra le
/// richieste, cosi' i test provano le chiamate vere (HTTP, intestazioni,
/// errori) senza rete.
class ServerFinto {
  ServerFinto._(this._server) {
    _server.listen((r) async {
      final corpo = await utf8.decoder.bind(r).join();
      final intestazioni = <String, String>{};
      r.headers.forEach((k, v) => intestazioni[k] = v.join(','));
      final ricevuta = RichiestaRicevuta(r.method, r.uri, intestazioni, corpo);
      richieste.add(ricevuta);
      final risposta = await gestore(ricevuta);
      r.response.statusCode = risposta.stato;
      r.response.headers.contentType = ContentType.json;
      if (risposta.corpo != null) r.response.write(jsonEncode(risposta.corpo));
      await r.response.close();
    });
  }

  static Future<ServerFinto> avvia() async => ServerFinto._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final richieste = <RichiestaRicevuta>[];
  FutureOr<Risposta> Function(RichiestaRicevuta r) gestore = (_) => const Risposta(404, {'message': 'non previsto'});

  String get indirizzo => 'http://127.0.0.1:${_server.port}';

  Future<void> ferma() => _server.close(force: true);
}

/// Un token di accesso finto ma ben formato (JWT non firmato) per [utente].
String tokenFinto(String utente, {String email = 'mario@esempio.it'}) {
  String parte(Map<String, Object?> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final scade = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  return '${parte({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${parte({'sub': utente, 'email': email, 'role': 'authenticated', 'aud': 'authenticated', 'exp': scade})}.firma';
}

/// La risposta di GoTrue a un accesso riuscito.
Map<String, Object?> sessioneFinta(String utente, {String email = 'mario@esempio.it'}) => {
  'access_token': tokenFinto(utente, email: email),
  'token_type': 'bearer',
  'expires_in': 3600,
  'expires_at': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000,
  'refresh_token': 'rinnovo',
  'user': {
    'id': utente,
    'aud': 'authenticated',
    'role': 'authenticated',
    'email': email,
    'app_metadata': <String, Object?>{},
    'user_metadata': <String, Object?>{},
    'created_at': '2026-12-01T00:00:00Z',
  },
};
