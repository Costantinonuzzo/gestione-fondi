import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:powersync/powersync.dart';

import 'registro.dart';

/// PIN valido: da 4 a 8 cifre.
bool pinValido(String pin) => RegExp(r'^\d{4,8}$').hasMatch(pin);

/// PBKDF2-HMAC-SHA256 (un solo blocco da 32 byte).
List<int> pbkdf2(List<int> password, List<int> sale, int iterazioni) {
  final hmac = Hmac(sha256, password);
  var u = hmac.convert([...sale, 0, 0, 0, 1]).bytes;
  final risultato = List<int>.of(u);
  for (var i = 1; i < iterazioni; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < risultato.length; j++) {
      risultato[j] ^= u[j];
    }
  }
  return risultato;
}

/// PIN salvato: sale casuale e impronta, mai il PIN in chiaro.
String codificaPin(String pin, {List<int>? sale, int iterazioni = 20000}) {
  final s = sale ?? List<int>.generate(16, (_) => Random.secure().nextInt(256));
  return jsonEncode({
    'sale': base64Encode(s),
    'iterazioni': iterazioni,
    'impronta': base64Encode(pbkdf2(utf8.encode(pin), s, iterazioni)),
  });
}

bool pinGiusto(String pin, String codificato) {
  try {
    final j = jsonDecode(codificato) as Map<String, Object?>;
    final atteso = base64Decode(j['impronta'] as String);
    final calcolato = pbkdf2(utf8.encode(pin), base64Decode(j['sale'] as String), j['iterazioni'] as int);
    if (atteso.length != calcolato.length) return false;
    var diverso = 0;
    for (var i = 0; i < atteso.length; i++) {
      diverso |= atteso[i] ^ calcolato[i];
    }
    return diverso == 0;
  } catch (_) {
    return false;
  }
}

class ImpostazioniBlocco {
  const ImpostazioniBlocco({this.pin, this.biometria = false, this.minuti = 1});

  /// PIN codificato (null = blocco spento).
  final String? pin;
  final bool biometria;

  /// Minuti fuori dall'app dopo cui si blocca (0 = subito).
  final int minuti;
  bool get attivo => pin != null;
}

/// Come e' andata una richiesta di impronta, volto o Windows Hello.
enum EsitoBiometria {
  riuscita,

  /// Chiusa dall'utente (o dal sistema, o scelto il PIN): nessun messaggio.
  annullata,

  /// Troppi tentativi: per un po' serve il PIN.
  bloccata,

  /// Sul dispositivo non ci sono impronte, volti o blocco schermo.
  nonConfigurata,
  errore;

  /// Cosa dire sotto i pulsanti (null = niente).
  String? messaggio(String nome) => switch (this) {
    bloccata => 'Troppi tentativi con $nome: usa il PIN o riprova più tardi.',
    nonConfigurata => 'Sul dispositivo non sono configurati impronta, volto o blocco schermo: usa il PIN.',
    errore => 'Sblocco con $nome non riuscito: usa il PIN.',
    riuscita || annullata => null,
  };
}

/// Traduce gli errori di local_auth: chiudere il riquadro non e' un errore.
EsitoBiometria esitoBiometria(LocalAuthExceptionCode codice) => switch (codice) {
  LocalAuthExceptionCode.userCanceled ||
  LocalAuthExceptionCode.systemCanceled ||
  LocalAuthExceptionCode.timeout ||
  LocalAuthExceptionCode.userRequestedFallback ||
  LocalAuthExceptionCode.authInProgress => EsitoBiometria.annullata,
  LocalAuthExceptionCode.temporaryLockout ||
  LocalAuthExceptionCode.biometricLockout => EsitoBiometria.bloccata,
  LocalAuthExceptionCode.noCredentialsSet ||
  LocalAuthExceptionCode.noBiometricsEnrolled ||
  LocalAuthExceptionCode.noBiometricHardware => EsitoBiometria.nonConfigurata,
  _ => EsitoBiometria.errore,
};

/// Impronta, volto o Windows Hello.
abstract interface class Biometria {
  /// Nome da mostrare ("l'impronta", "Windows Hello"...).
  String get nome;
  Future<bool> disponibile();
  Future<EsitoBiometria> verifica(String motivo);
}

class BiometriaDispositivo implements Biometria {
  final _auth = LocalAuthentication();

  @override
  String get nome => switch (defaultTargetPlatform) {
    TargetPlatform.windows => 'Windows Hello',
    TargetPlatform.iOS || TargetPlatform.macOS => 'Face ID o Touch ID',
    _ => 'l\'impronta o lo sblocco del telefono',
  };

  @override
  Future<bool> disponibile() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (e) {
      Registro.avviso('Biometria non disponibile', e);
      return false;
    }
  }

  @override
  Future<EsitoBiometria> verifica(String motivo) async {
    try {
      final ok = await _auth.authenticate(localizedReason: motivo, persistAcrossBackgrounding: true);
      return ok ? EsitoBiometria.riuscita : EsitoBiometria.annullata;
    } on LocalAuthException catch (e) {
      final esito = esitoBiometria(e.code);
      switch (esito) {
        case EsitoBiometria.errore:
          Registro.errore('Biometria non riuscita', e);
        case EsitoBiometria.bloccata || EsitoBiometria.nonConfigurata:
          Registro.avviso('Biometria: ${e.code.name}', e.description);
        case EsitoBiometria.riuscita || EsitoBiometria.annullata:
          break;
      }
      return esito;
    } catch (e) {
      Registro.errore('Biometria non riuscita', e);
      return EsitoBiometria.errore;
    }
  }
}

/// Blocco dell'app con PIN (e, se si vuole, impronta) su questo dispositivo.
/// Le impostazioni stanno nella tabella locale "impostazioni": non si sincronizzano.
class GestoreBlocco extends ChangeNotifier {
  GestoreBlocco(this.db, {this.biometria, DateTime Function()? orologio})
    : _adesso = orologio ?? DateTime.now;

  final PowerSyncDatabase db;
  final Biometria? biometria;
  final DateTime Function() _adesso;

  static const _pin = 'blocco_pin';
  static const _biometria = 'blocco_biometria';
  static const _minuti = 'blocco_minuti';
  static const maxTentativi = 5;
  static const pausa = Duration(seconds: 30);

  var impostazioni = const ImpostazioniBlocco();

  /// Le impostazioni non sono ancora state lette: lo schermo resta coperto.
  bool caricato = false;
  bool bloccato = false;

  /// Perche' l'ultimo sblocco con l'impronta non e' andato (null = niente da dire).
  String? problemaBiometria;
  DateTime? _fuoriDal;
  int _sbagliati = 0;
  DateTime? _riprovaDopo;

  /// Secondi d'attesa dopo troppi PIN sbagliati (0 = si puo' riprovare).
  int get attesa {
    final r = _riprovaDopo;
    if (r == null) return 0;
    final s = r.difference(_adesso()).inSeconds;
    return s > 0 ? s + 1 : 0;
  }

  Future<String?> _leggi(String chiave) async =>
      (await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [chiave]))?['valore'] as String?;

  Future<void> _scrivi(String chiave, String? valore) => db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM impostazioni WHERE id = ?', [chiave]);
    if (valore != null) {
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [chiave, valore]);
    }
  });

  /// All'avvio: se il blocco e' attivo l'app parte bloccata.
  Future<void> carica() async {
    await _ricarica();
    bloccato = impostazioni.attivo;
    caricato = true;
    notifyListeners();
  }

  Future<void> _ricarica() async {
    impostazioni = ImpostazioniBlocco(
      pin: await _leggi(_pin),
      biometria: await _leggi(_biometria) == '1',
      minuti: int.tryParse(await _leggi(_minuti) ?? '') ?? 1,
    );
  }

  Future<void> impostaPin(String pin) async {
    if (!pinValido(pin)) throw ArgumentError('Il PIN deve avere da 4 a 8 cifre.');
    await _scrivi(_pin, codificaPin(pin));
    await _ricarica();
    notifyListeners();
  }

  /// Toglie il blocco (PIN e impronta).
  Future<void> togli() async {
    await _scrivi(_pin, null);
    await _scrivi(_biometria, null);
    await _ricarica();
    bloccato = false;
    notifyListeners();
  }

  Future<void> impostaBiometria(bool attiva) async {
    await _scrivi(_biometria, attiva ? '1' : '0');
    await _ricarica();
    notifyListeners();
  }

  Future<void> impostaMinuti(int minuti) async {
    await _scrivi(_minuti, '$minuti');
    await _ricarica();
    notifyListeners();
  }

  bool verificaPin(String pin) => impostazioni.pin != null && pinGiusto(pin, impostazioni.pin!);

  /// Sblocca col PIN. Dopo [maxTentativi] errori bisogna aspettare [pausa].
  bool sbloccaConPin(String pin) {
    if (attesa > 0) return false;
    if (verificaPin(pin)) {
      _sbagliati = 0;
      _riprovaDopo = null;
      bloccato = false;
      notifyListeners();
      return true;
    }
    if (++_sbagliati >= maxTentativi) {
      _sbagliati = 0;
      _riprovaDopo = _adesso().add(pausa);
    }
    notifyListeners();
    return false;
  }

  Future<bool> sbloccaConBiometria() async {
    final b = biometria;
    if (b == null || !impostazioni.biometria) return false;
    final esito = await b.verifica('Sblocca Gestione Fondi');
    problemaBiometria = esito.messaggio(b.nome);
    if (esito == EsitoBiometria.riuscita) bloccato = false;
    notifyListeners();
    return esito == EsitoBiometria.riuscita;
  }

  /// L'app non e' piu' visibile.
  void fuori() => _fuoriDal ??= _adesso();

  /// L'app torna visibile: si blocca se e' rimasta fuori abbastanza.
  void dentro() {
    final dal = _fuoriDal;
    _fuoriDal = null;
    if (!impostazioni.attivo || bloccato || dal == null) return;
    if (_adesso().difference(dal) >= Duration(minutes: impostazioni.minuti)) {
      bloccato = true;
      problemaBiometria = null;
      notifyListeners();
    }
  }
}
