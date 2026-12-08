import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:timezone/timezone.dart' as tz;

import 'archivio.dart';
import 'registro.dart';

/// Il modo in cui il dispositivo mostra le notifiche.
abstract class CanaleNotifiche {
  /// Se il sistema sa mostrare da solo gli avvisi programmati, anche ad app chiusa,
  /// e toglierli quando cambiano (Android). Su Windows, senza installer MSIX,
  /// gli avvisi programmati non si possono togliere: lì li mostra l'app.
  bool get programmabile;

  Future<void> inizializza();

  /// Chiede il permesso di mostrare notifiche dove serve (Android 13+).
  Future<bool> chiediPermesso();

  /// [avviso]: avvisi sui movimenti e sui budget (canale a parte dalle scadenze).
  Future<void> mostra(int id, String titolo, String testo, {bool avviso = false});

  /// Sostituisce tutti gli avvisi programmati con [promemoria].
  Future<void> programma(List<Promemoria> promemoria);
}

class NotificheDiSistema implements CanaleNotifiche {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _pronto = false;

  static const _dettagli = NotificationDetails(
    android: AndroidNotificationDetails(
      'scadenze',
      'Scadenze',
      channelDescription: 'Promemoria di bollette, abbonamenti e altre spese ricorrenti',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static const _dettagliAvvisi = NotificationDetails(
    android: AndroidNotificationDetails(
      'avvisi',
      'Avvisi sui movimenti',
      channelDescription: 'Movimenti nuovi, spese grandi, addebiti doppi e budget',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static bool get supportato => !kIsWeb && (Platform.isAndroid || Platform.isWindows);

  @override
  bool get programmabile => !kIsWeb && Platform.isAndroid;

  @override
  Future<void> inizializza() async {
    if (_pronto || !supportato) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        windows: WindowsInitializationSettings(
          appName: 'Gestione Fondi',
          appUserModelId: 'GestioneFondi.App',
          guid: 'e8599616-6803-4bb5-8432-3608506b28f9',
        ),
      ),
    );
    _pronto = true;
  }

  @override
  Future<bool> chiediPermesso() async {
    if (!supportato) return false;
    await inizializza();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    return await android.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> mostra(int id, String titolo, String testo, {bool avviso = false}) async {
    if (!supportato) return;
    await inizializza();
    await _plugin.show(
      id: id,
      title: titolo,
      body: testo,
      notificationDetails: avviso ? _dettagliAvvisi : _dettagli,
    );
  }

  @override
  Future<void> programma(List<Promemoria> promemoria) async {
    if (!programmabile) return;
    await inizializza();
    await _plugin.cancelAllPendingNotifications();
    for (final p in promemoria) {
      await _plugin.zonedSchedule(
        id: p.id,
        title: p.titolo,
        body: p.testo,
        // l'ora locale è già calcolata: basta l'istante, espresso in UTC
        scheduledDate: tz.TZDateTime.from(p.quando.toUtc(), tz.UTC),
        notificationDetails: _dettagli,
        // non serve la precisione al minuto: niente permesso per le sveglie esatte
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}

/// Tiene allineati gli avvisi alle scadenze: li programma (Android) o li mostra
/// mentre l'app è aperta (Windows), senza mai ripetere lo stesso avviso.
class GestorePromemoria {
  GestorePromemoria(this.archivio, this.canale, {DateTime Function()? adesso})
    : adesso = adesso ?? DateTime.now;

  final Archivio archivio;
  final CanaleNotifiche canale;
  final DateTime Function() adesso;

  StreamSubscription<void>? _ascolto;
  Timer? _timer;
  Timer? _attesa;
  Future<void>? _inCorso;

  void avvia() {
    _ascolto ??= archivio.db
        .watch('SELECT 1', triggerOnTables: const {'recurrences', 'transactions', 'impostazioni'})
        .listen((_) => _programmaAggiornamento());
    // ogni quarto d'ora controlla se è arrivata l'ora di qualche avviso
    _timer ??= Timer.periodic(const Duration(minutes: 15), (_) => aggiorna());
    unawaited(archivio.promemoria.pulisci().catchError((Object _) {}));
  }

  void ferma() {
    _ascolto?.cancel();
    _timer?.cancel();
    _attesa?.cancel();
    _ascolto = null;
    _timer = null;
  }

  // durante un import arrivano molte modifiche di fila: si aspetta che finiscano
  void _programmaAggiornamento() {
    _attesa?.cancel();
    _attesa = Timer(const Duration(seconds: 2), aggiorna);
  }

  Future<void> aggiorna() => _inCorso ??= _aggiorna().whenComplete(() => _inCorso = null);

  Future<void> _aggiorna() async {
    try {
      final p = archivio.promemoria;
      if (!await p.attivi()) {
        await canale.programma(const []);
        return;
      }
      final scadenze = await p.scadenze();
      final ora = await p.ora();
      final ora0 = adesso();
      if (canale.programmabile) {
        final futuri = pianificaPromemoria(
          scadenze,
          dal: ora0,
          al: ora0.add(const Duration(days: 60)),
          ora: ora,
        );
        await canale.programma(futuri);
        // affidati al sistema: non vanno mostrati di nuovo dall'app
        await p.segnaMostrati(futuri.map((x) => x.chiave));
      }
      // avvisi la cui ora è passata da meno di un giorno e non ancora mostrati
      final oggi = DateTime(ora0.year, ora0.month, ora0.day);
      final recenti = [
        for (final x in pianificaPromemoria(
          scadenze,
          dal: ora0.subtract(const Duration(days: 1)),
          al: ora0,
          ora: ora,
        ))
          if (!x.scadenza.isBefore(oggi)) x,
      ];
      final gia = await p.giaMostrati(recenti.map((x) => x.chiave));
      // per ogni scadenza basta l'avviso più vicino
      final perScadenza = <String, Promemoria>{};
      for (final x in recenti) {
        if (gia.contains(x.chiave)) continue;
        final k = x.chiave.substring(0, x.chiave.lastIndexOf(':'));
        final prima = perScadenza[k];
        if (prima == null || x.giorni < prima.giorni) perScadenza[k] = x;
      }
      for (final x in perScadenza.values.take(5)) {
        final m = x.mostratoIl(ora0);
        await canale.mostra(m.id, m.titolo, m.testo);
      }
      await p.segnaMostrati(recenti.where((x) => !gia.contains(x.chiave)).map((x) => x.chiave));
    } catch (e, st) {
      // un avviso mancato non deve fermare l'app
      Registro.errore('Promemoria non aggiornati', e, st);
    }
  }

  /// Mostra subito una notifica di prova.
  Future<bool> prova() async {
    final permesso = await canale.chiediPermesso();
    await canale.mostra(
      1,
      'Promemoria attivi',
      'Così ti avviso prima di bollette, abbonamenti e altre scadenze.',
    );
    return permesso;
  }
}
