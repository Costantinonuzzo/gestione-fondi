import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../configurazione.dart';
import 'errori.dart';
import 'registro.dart';

/// Esito dell'invio di una modifica al server.
enum EsitoInvio { inviato, rifiutato }

/// Codici Postgres/PostgREST che non migliorano riprovando: dati non validi,
/// vincoli violati, permessi negati, errori sollevati dai nostri trigger.
bool erroreDefinitivo(String? codice) {
  if (codice == null) return false;
  return codice.startsWith('22') || // dati non validi
      codice.startsWith('23') || // vincoli (doppioni, chiavi esterne)
      codice == '42501' || // permesso negato (RLS)
      codice == 'P0001' || // raise exception nei trigger
      codice.startsWith('PGRST1') ||
      codice.startsWith('PGRST2');
}

/// Scrive su Supabase una modifica della coda locale.
abstract interface class ScrittoreRemoto {
  Future<void> upsert(String tabella, Map<String, dynamic> valori);
  Future<void> aggiorna(String tabella, String id, Map<String, dynamic> valori);
  Future<void> elimina(String tabella, String id);
}

class ScrittoreSupabase implements ScrittoreRemoto {
  ScrittoreSupabase(this.client);
  final SupabaseClient client;

  @override
  Future<void> upsert(String tabella, Map<String, dynamic> valori) => client.from(tabella).upsert(valori);

  @override
  Future<void> aggiorna(String tabella, String id, Map<String, dynamic> valori) =>
      client.from(tabella).update(valori).eq('id', id);

  @override
  Future<void> elimina(String tabella, String id) => client.from(tabella).delete().eq('id', id);
}

/// Colonne che nel database locale sono testo JSON e sul server jsonb o array:
/// vanno inviate come valori JSON, non come stringhe.
const colonneJson = <String, Set<String>>{
  'rules': {'condizioni', 'azioni'},
  'payees': {'alias'},
  'recurrences': {'giorni_preavviso'},
  'insights': {'dati'},
};

Map<String, dynamic> valoriPerServer(String tabella, Map<String, dynamic> valori) {
  final json = colonneJson[tabella];
  if (json == null) return valori;
  return {
    for (final e in valori.entries)
      e.key: json.contains(e.key) && e.value is String ? jsonDecode(e.value as String) : e.value,
  };
}

/// Svuota la coda di invio una transazione locale alla volta.
/// Gli errori temporanei (rete) vengono rilanciati: PowerSync riprova da solo.
/// Gli errori definitivi vengono registrati in [rifiuti] e la coda prosegue,
/// altrimenti un solo dato sbagliato bloccherebbe tutti gli invii successivi.
Future<void> inviaModifiche(
  PowerSyncDatabase db,
  ScrittoreRemoto scrittore, {
  void Function(CrudEntry voce, Object errore)? rifiuti,
}) async {
  while (true) {
    final transazione = await db.getNextCrudTransaction();
    if (transazione == null) return;
    for (final voce in transazione.crud) {
      try {
        switch (voce.op) {
          case UpdateType.put:
            await scrittore.upsert(voce.table, valoriPerServer(voce.table, {...?voce.opData, 'id': voce.id}));
          case UpdateType.patch:
            await scrittore.aggiorna(voce.table, voce.id, valoriPerServer(voce.table, {...?voce.opData}));
          case UpdateType.delete:
            await scrittore.elimina(voce.table, voce.id);
        }
      } on PostgrestException catch (e) {
        if (!erroreDefinitivo(e.code)) rethrow;
        rifiuti?.call(voce, e);
      }
    }
    await transazione.complete();
  }
}

class _AutenticatoreSupabase implements Authenticator {
  _AutenticatoreSupabase(this.auth);
  final GoTrueClient auth;

  @override
  Future<String> resolveCredentials(Future<void> abortSignal) async {
    var sessione = auth.currentSession;
    if (sessione == null) throw StateError('Nessun utente collegato');
    if (sessione.isExpired) {
      sessione = (await auth.refreshSession()).session ?? sessione;
    }
    return sessione.accessToken;
  }

  @override
  void invalidateCredentials() {
    unawaited(auth.refreshSession().then((_) {}, onError: (_) {}));
  }
}

/// Accesso, collegamento di PowerSync e operazioni che richiedono la rete.
class Sincronizzazione {
  Sincronizzazione(this.db, this.client);

  final PowerSyncDatabase db;
  final SupabaseClient client;

  /// Ultimo dato rifiutato dal server, da mostrare all'utente.
  final ultimoRifiuto = ValueNotifier<String?>(null);

  /// Vero da quando [collega] e' stato chiamato: prima lo stato della
  /// sincronizzazione non dice niente (schermata di accesso, test).
  final collegamentoRichiesto = ValueNotifier<bool>(false);

  /// Vero da quando l'utente esce di sua volonta' (Esci, Elimina account):
  /// cosi' il ritorno alla schermata di accesso non passa per sessione scaduta.
  bool uscitaVolontaria = false;

  static const _chiaveUtente = 'utente_dispositivo';

  GoTrueClient get auth => client.auth;
  String? get utenteId => auth.currentUser?.id;
  String? get email => auth.currentUser?.email;

  /// Modifiche salvate su questo dispositivo e non ancora arrivate al server.
  Future<int> modificheInAttesa() async => (await db.getUploadQueueStats()).count;

  /// Come [modificheInAttesa], aggiornato a ogni cambiamento.
  Stream<int> osservaModificheInAttesa() =>
      db.watch('SELECT count(*) AS n FROM ps_crud').map((r) => r.first['n'] as int);

  /// Sullo stesso dispositivo entra una persona diversa dall'ultima (la sessione
  /// di prima era scaduta senza "Esci"): i dati di prima, anche quelli non
  /// inviati, non devono vedersi. Con la stessa persona non si tocca niente.
  Future<void> preparaPerUtente(String id) async {
    final r = await db.getOptional('SELECT valore FROM impostazioni WHERE id = ?', [_chiaveUtente]);
    final precedente = r?['valore'] as String?;
    if (precedente == id) return;
    if (precedente != null) {
      await db.disconnectAndClear();
      Registro.avviso('Dati del dispositivo azzerati: è entrato un altro utente');
    }
    await db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM impostazioni WHERE id = ?', [_chiaveUtente]);
      await tx.execute('INSERT INTO impostazioni (id, valore) VALUES (?, ?)', [_chiaveUtente, id]);
    });
  }

  Future<void> collega() async {
    final id = utenteId;
    if (id == null) return;
    uscitaVolontaria = false;
    await preparaPerUtente(id);
    collegamentoRichiesto.value = true;
    final uploader = MutationUploader(
      (db) => inviaModifiche(
        db,
        ScrittoreSupabase(client),
        rifiuti: (voce, errore) {
          ultimoRifiuto.value = '${voce.table}: $errore';
          Registro.errore('Modifica rifiutata dal server (${voce.table} ${voce.id})', errore);
        },
      ),
    );
    if (Configurazione.sincronizzazioneConfigurata) {
      await db.connect(
        connector: ConnectRequest(
          endpoint: Configurazione.powersyncUrl,
          authenticator: _AutenticatoreSupabase(auth),
          uploader: uploader,
        ),
      );
    } else {
      // Senza PowerSync i dati vengono comunque inviati a Supabase,
      // ma non arrivano quelli creati sugli altri dispositivi.
      await db.connect(connector: ConnectRequest.uploadOnly(uploader));
    }
  }

  Future<void> accedi(String email, String password) =>
      auth.signInWithPassword(email: email.trim(), password: password);

  /// Restituisce true se serve confermare l'email prima di accedere.
  Future<bool> registrati(String email, String password, String nome) async {
    final r = await auth.signUp(email: email.trim(), password: password, data: {'nome': nome.trim()});
    return r.session == null;
  }

  /// Password dimenticata: manda l'email col codice di recupero (serve che il
  /// modello "Reset Password" di Supabase contenga {{ .Token }}).
  Future<void> inviaCodiceRecupero(String email) => auth.resetPasswordForEmail(email.trim());

  /// Entra col codice ricevuto per email e imposta la nuova password.
  Future<void> recuperaConCodice(String email, String codice, String nuovaPassword) async {
    await auth.verifyOTP(email: email.trim(), token: codice.trim(), type: OtpType.recovery);
    await auth.updateUser(UserAttributes(password: nuovaPassword));
  }

  /// Cambia la password di chi e' collegato.
  Future<void> cambiaPassword(String nuovaPassword) =>
      auth.updateUser(UserAttributes(password: nuovaPassword));

  Future<void> esci() async {
    uscitaVolontaria = true;
    await db.disconnectAndClear();
    await auth.signOut();
  }

  /// Cancella l'account e tutti i suoi dati sul server (funzione Edge
  /// "elimina-account", richiesta da Google Play), poi svuota questo
  /// dispositivo e dimentica la sessione. Se il server rifiuta, lancia
  /// un'eccezione col messaggio da mostrare e non tocca niente in locale.
  Future<void> eliminaAccount() async {
    try {
      await client.functions.invoke('elimina-account', method: HttpMethod.post).timeout(attesaServer);
    } on FunctionException catch (e) {
      if (e.status == 404) {
        throw Exception('La funzione "elimina-account" non è ancora pubblicata su Supabase.');
      }
      throw Exception(messaggioErrore(e));
    } on TimeoutException catch (e) {
      throw Exception(messaggioErrore(e));
    }
    uscitaVolontaria = true;
    await db.disconnectAndClear();
    try {
      // l'utente sul server non c'e' piu': basta dimenticare la sessione qui
      await auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // la sessione era gia' sparita
    }
  }

  /// Crea un invito nello spazio condiviso e ne restituisce il codice.
  Future<String> creaInvito(String spaceId, String email) async {
    final riga = await client
        .from('space_invites')
        .insert({
          'space_id': spaceId,
          'email': email.trim().toLowerCase(),
          'ruolo': 'owner',
          'invited_by': utenteId,
        })
        .select('token')
        .single()
        .timeout(attesaServer);
    return riga['token'] as String;
  }

  /// Accetta un invito: lo spazio arriva con la sincronizzazione.
  Future<void> accettaInvito(String codice) =>
      client.rpc('accetta_invito', params: {'p_token': codice.trim()}).timeout(attesaServer);
}
