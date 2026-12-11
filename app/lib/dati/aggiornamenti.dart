import 'dart:convert';
import 'dart:io' show Platform;

import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException, HttpMethod, SupabaseClient;

import 'errori.dart' show attesaServer;

/// Numero di questa versione: quello della release su GitHub ("build-N"),
/// passato dalle GitHub Actions con --dart-define=VERSIONE_APP=N.
/// Vale 0 nelle build fatte a mano e nei test: in quel caso non si controlla nulla.
const versioneApp = int.fromEnvironment('VERSIONE_APP');

/// Una versione pubblicata, la pagina della release e il file da scaricare
/// per questo dispositivo (installer per Windows, APK per Android).
class VersioneDisponibile {
  const VersioneDisponibile(this.numero, this.pagina, {this.scarica});
  final int numero;
  final Uri pagina;
  final Uri? scarica;
}

/// Il nome del campo con il file per questo sistema, nella risposta della funzione.
String? get _campoFile => Platform.isWindows ? 'windows' : (Platform.isAndroid ? 'android' : null);

/// Da dove si legge l'ultima versione pubblicata.
abstract interface class FonteVersioni {
  /// null se non si riesce a saperlo (niente rete, funzione non pubblicata...).
  Future<VersioneDisponibile?> ultima();
}

/// Legge l'ultima versione dalla funzione "versione" di Supabase.
class FonteVersioniSupabase implements FonteVersioni {
  FonteVersioniSupabase(this.client);
  final SupabaseClient client;

  @override
  Future<VersioneDisponibile?> ultima() async {
    try {
      final r = await client.functions.invoke('versione', method: HttpMethod.get).timeout(attesaServer);
      final d = r.data is String ? jsonDecode(r.data as String) : r.data;
      if (d is! Map) return null;
      final numero = d['numero'];
      final pagina = Uri.tryParse('${d['pagina'] ?? ''}');
      if (numero is! int || pagina == null || !pagina.hasScheme) return null;
      final campo = _campoFile;
      final file = campo == null ? null : Uri.tryParse('${d[campo] ?? ''}');
      return VersioneDisponibile(numero, pagina, scarica: file != null && file.hasScheme ? file : null);
    } on FunctionException catch (_) {
      return null;
    } catch (_) {
      return null;
    }
  }
}

/// Decide quando proporre l'aggiornamento: al massimo ogni [intervallo], e se
/// l'utente risponde "Più tardi" non si ripropone la stessa versione per [pausa].
class ControlloAggiornamenti {
  ControlloAggiornamenti(this.db, this.fonte, {this.versione = versioneApp, DateTime Function()? orologio})
    : _adesso = orologio ?? DateTime.now;

  final PowerSyncDatabase db;
  final FonteVersioni fonte;

  /// Versione installata.
  final int versione;
  final DateTime Function() _adesso;

  static const intervallo = Duration(hours: 6);
  static const pausa = Duration(hours: 24);
  static const _chiave = 'aggiornamento_rimandato';

  DateTime? _ultimoControllo;

  /// Esito dell'ultima lettura: false se non si è riusciti a sapere l'ultima versione.
  bool? raggiungibile;

  /// Le build senza numero (a mano, test) non controllano.
  bool get attivo => versione > 0;

  /// La versione nuova da proporre adesso, se c'è. Con [forza] si chiede
  /// subito, anche se l'utente l'aveva rimandata.
  Future<VersioneDisponibile?> daProporre({bool forza = false}) async {
    final v = await nuova(forza: forza);
    if (v == null || forza) return v;
    final rimandata = await _rimandata();
    if (rimandata != null && rimandata.numero == v.numero && _adesso().difference(rimandata.quando) < pausa) {
      return null;
    }
    return v;
  }

  /// La versione pubblicata se è più nuova di quella installata.
  Future<VersioneDisponibile?> nuova({bool forza = false}) async {
    if (!attivo) return null;
    final adesso = _adesso();
    if (!forza && _ultimoControllo != null && adesso.difference(_ultimoControllo!) < intervallo) {
      return null;
    }
    final v = await fonte.ultima();
    raggiungibile = v != null;
    // se non si è riusciti a leggere, si riprova alla prossima occasione
    if (v != null) _ultimoControllo = adesso;
    return v != null && v.numero > versione ? v : null;
  }

  /// L'utente ha scelto "Più tardi".
  Future<void> rimanda(VersioneDisponibile v) => db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiave]);
    await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [
      _chiave,
      jsonEncode({'numero': v.numero, 'quando': _adesso().toUtc().toIso8601String()}),
    ]);
  });

  Future<({int numero, DateTime quando})?> _rimandata() async {
    final r = await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiave]);
    if (r == null) return null;
    try {
      final j = jsonDecode(r['valore'] as String) as Map<String, dynamic>;
      return (numero: j['numero'] as int, quando: DateTime.parse(j['quando'] as String));
    } catch (_) {
      return null;
    }
  }
}
