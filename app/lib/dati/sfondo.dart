import 'dart:async';
import 'dart:io' show Directory, Platform;
import 'dart:isolate';
import 'dart:ui' show DartPluginRegistrant, IsolateNameServer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

import '../configurazione.dart';
import 'archivio.dart';
import 'avvisi.dart';
import 'banca.dart';
import 'cifratura.dart';
import 'coppia.dart';
import 'interessi_deposito.dart';
import 'notifiche.dart';
import 'schema.dart';
import 'sincronizzazione.dart';
import 'widget_home.dart';
import 'registro.dart';

/// Nome del lavoro periodico registrato in Android.
const compitoSfondo = 'aggiorna-banca-e-avvisi';

/// Ogni quanto, ad app chiusa: la banca concede 4 letture al giorno senza l'utente.
const intervalloSfondo = Duration(hours: 6);

const _nomePorta = 'gestione_fondi_app_aperta';

/// Aggiornamento della banca e avvisi ad app chiusa (solo Android).
class LavoroInSfondo {
  static bool get supportato => !kIsWeb && Platform.isAndroid;

  static bool _inizializzato = false;

  /// Registra o toglie il lavoro periodico.
  static Future<void> imposta({required bool attivo}) async {
    if (!supportato) return;
    try {
      if (!_inizializzato) {
        await Workmanager().initialize(eseguiInSfondo);
        _inizializzato = true;
      }
      if (attivo) {
        await Workmanager().registerPeriodicTask(
          compitoSfondo,
          compitoSfondo,
          frequency: intervalloSfondo,
          constraints: Constraints(networkType: NetworkType.connected),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        );
      } else {
        await Workmanager().cancelByUniqueName(compitoSfondo);
      }
    } catch (e) {
      Registro.errore('Lavoro in sfondo non impostato', e);
    }
  }

  static ReceivePort? _porta;

  /// Nell'app aperta: se il lavoro in sfondo parte mentre l'app e' viva,
  /// chiede a lei di aggiornare (stessa sessione, stesso database).
  static void ascolta(Future<void> Function() aggiorna) {
    if (!supportato || _porta != null) return;
    final porta = ReceivePort();
    IsolateNameServer.removePortNameMapping(_nomePorta);
    IsolateNameServer.registerPortWithName(porta.sendPort, _nomePorta);
    porta.listen((messaggio) async {
      if (messaggio is! SendPort) return;
      messaggio.send('ricevuto');
      try {
        await aggiorna();
      } catch (e) {
        Registro.errore('Aggiornamento chiesto dal lavoro in sfondo non riuscito', e);
      }
      messaggio.send('fatto');
    });
    _porta = porta;
  }
}

@pragma('vm:entry-point')
void eseguiInSfondo() {
  Workmanager().executeTask((compito, _) async {
    try {
      await lavoroInSfondo();
    } catch (e, st) {
      Registro.errore('Lavoro in sfondo non riuscito', e, st);
    }
    // anche se non riesce, si riprova al prossimo giro
    return true;
  });
}

/// Se l'app e' aperta lascia fare a lei; altrimenti apre database e sessione,
/// scarica i dati, legge la banca, controlla gli avvisi e invia le modifiche.
Future<void> lavoroInSfondo() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  if (await _chiediAllApp()) return;

  await Supabase.initialize(
    url: Configurazione.supabaseUrl,
    publishableKey: Configurazione.supabaseChiave,
    authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
  );
  final client = Supabase.instance.client;
  if (client.auth.currentSession == null) return;

  final supporto = (await getApplicationSupportDirectory()).path;
  await Registro.avvia(Directory(supporto));
  final percorso = p.join(supporto, 'gestione_fondi.db');
  // solo la chiave gia' salvata: creare la chiave e cifrare il database tocca all'app
  final apertura = await cifraturaPerSfondo(percorso, CustodeChiaveSistema());
  if (apertura == null) return;
  final db = PowerSyncDatabase(schema: schema, path: percorso, encryption: apertura.cifratura);
  await db.initialize();
  try {
    final sinc = Sincronizzazione(db, client);
    final archivio = Archivio(db, utenteId: () => sinc.utenteId);
    final inizio = DateTime.now();
    await sinc.collega();
    await _aspettaDati(db, inizio);

    final banca = SincronizzatoreBanca(archivio, PonteBancaSupabase(client, inSfondo: true));
    await banca.aggiornaTutti(ogni: intervalloSfondo - const Duration(minutes: 30));

    await DivisioneAutomatica(archivio).applica();
    await InteressiAutomatici(archivio).applica();
    final avvisi = GestoreAvvisi(archivio, NotificheDiSistema(), pronto: () => true);
    await avvisi.controlla();
    await AggiornaWidget(archivio).aggiorna();

    await _aspettaInvio(db);
  } finally {
    await db.disconnect();
    await db.close();
  }
}

/// True se l'app aperta ha preso il lavoro e l'ha finito.
Future<bool> _chiediAllApp() async {
  final app = IsolateNameServer.lookupPortByName(_nomePorta);
  if (app == null) return false;
  final risposte = ReceivePort();
  final coda = StreamQueue(risposte);
  try {
    app.send(risposte.sendPort);
    // nessuna risposta: l'app non c'e' piu', il nome e' rimasto registrato
    final primo = await coda.next.timeout(const Duration(seconds: 10), onTimeout: () => null);
    if (primo != 'ricevuto') {
      IsolateNameServer.removePortNameMapping(_nomePorta);
      return false;
    }
    await coda.next.timeout(const Duration(minutes: 5), onTimeout: () => null);
    return true;
  } finally {
    risposte.close();
  }
}

/// Aspetta che arrivino i dati del server (al massimo un minuto).
Future<void> _aspettaDati(PowerSyncDatabase db, DateTime dal) async {
  if (!Configurazione.sincronizzazioneConfigurata) return;
  bool fatto(SyncStatus s) =>
      s.connected &&
      !s.downloading &&
      (s.lastSyncedAt?.isAfter(dal.subtract(const Duration(seconds: 1))) ?? false);
  if (fatto(db.currentStatus)) return;
  try {
    await db.statusStream.firstWhere(fatto).timeout(const Duration(minutes: 1));
  } on TimeoutException {
    Registro.avviso('Dati del server non arrivati in tempo: si prosegue con quelli locali');
  }
}

/// Aspetta che le modifiche salvate partano verso il server (al massimo un minuto).
Future<void> _aspettaInvio(PowerSyncDatabase db) async {
  final limite = DateTime.now().add(const Duration(minutes: 1));
  while (DateTime.now().isBefore(limite)) {
    if (await db.getNextCrudTransaction() == null) return;
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}

/// Coda minima sopra uno stream di messaggi (senza dipendere da package:async).
class StreamQueue {
  StreamQueue(Stream<Object?> stream) {
    _sub = stream.listen((m) {
      if (_attese.isNotEmpty) {
        _attese.removeAt(0).complete(m);
      } else {
        _arrivati.add(m);
      }
    });
  }

  late final StreamSubscription<Object?> _sub;
  final _arrivati = <Object?>[];
  final _attese = <Completer<Object?>>[];

  Future<Object?> get next {
    if (_arrivati.isNotEmpty) return Future.value(_arrivati.removeAt(0));
    final c = Completer<Object?>();
    _attese.add(c);
    return c.future;
  }

  Future<void> cancel() => _sub.cancel();
}
