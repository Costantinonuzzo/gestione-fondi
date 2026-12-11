import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'aggiornamenti.dart' show versioneApp;
import 'errori.dart';
import 'registro.dart';

/// Dove finisce una segnalazione: la tabella "segnalazioni" di Supabase.
abstract interface class ScrittoreSegnalazioni {
  Future<void> inserisci(Map<String, dynamic> riga);
}

class ScrittoreSegnalazioniSupabase implements ScrittoreSegnalazioni {
  ScrittoreSegnalazioniSupabase(this.client);
  final SupabaseClient client;

  @override
  Future<void> inserisci(Map<String, dynamic> riga) =>
      client.from('segnalazioni').insert(riga).timeout(attesaServer);
}

/// Mostrato finche' sul server manca la tabella delle segnalazioni (SQL non ancora eseguito).
const testoServerNonPronto = 'Il server non è ancora pronto a ricevere le segnalazioni';

enum EsitoSegnalazione {
  /// Arrivata al server.
  inviata,

  /// Salvata sul dispositivo: parte da sola appena c'e' la rete.
  inCoda,
}

/// Segnalazioni di problemi scritte dall'utente (Profilo > Segnala un problema).
/// Si salvano prima sul dispositivo e si inviano appena possibile, in ordine:
/// cosi' si possono scrivere anche senza rete. L'id lo decide l'app, quindi un
/// invio ripetuto dopo un errore a meta' non crea doppioni.
class ArchivioSegnalazioni {
  ArchivioSegnalazioni(this.db, {this.scrittore, this.versione = versioneApp});

  final PowerSyncDatabase db;
  final ScrittoreSegnalazioni? scrittore;
  final int versione;

  /// Ultimo errore di invio (null se l'ultimo invio e' andato bene).
  final errore = ValueNotifier<String?>(null);
  Future<bool>? _invio;
  StreamSubscription<SyncStatus>? _rete;
  bool _eraCollegato = false;

  /// "windows 10.0 (Build 22631)" o "android 14": aiuta a riprodurre il problema.
  static String get sistema =>
      kIsWeb ? 'web' : '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';

  /// Segnalazioni ancora da inviare.
  Stream<int> inCoda() =>
      db.watch('SELECT COUNT(*) AS n FROM segnalazioni_in_coda').map((r) => r.first['n'] as int);

  /// Salva la segnalazione e prova a inviarla subito.
  Future<EsitoSegnalazione> invia({required String testo, String? atteso, bool conRegistro = true}) async {
    final t = testo.trim();
    if (t.isEmpty) throw ArgumentError('Scrivi cosa è successo');
    final a = atteso?.trim();
    await db.execute(
      'INSERT INTO segnalazioni_in_coda (id, testo, atteso, registro, versione, sistema, creata_il) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        const Uuid().v4(),
        _accorcia(t, 4000),
        a == null || a.isEmpty ? null : _accorcia(a, 4000),
        conRegistro ? _accorcia(Registro.rapporto(versione: versione), 30000) : null,
        versione,
        _accorcia(sistema, 200),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    return await spedisci() ? EsitoSegnalazione.inviata : EsitoSegnalazione.inCoda;
  }

  /// Invia quello che e' in coda, una alla volta. True se la coda e' vuota alla fine.
  Future<bool> spedisci() => _invio ??= _spedisci().whenComplete(() => _invio = null);

  Future<bool> _spedisci() async {
    final s = scrittore;
    if (s == null) return false;
    final coda = await db.getAll('SELECT * FROM segnalazioni_in_coda ORDER BY creata_il');
    for (final r in coda) {
      final id = r['id'] as String;
      try {
        await s.inserisci({
          'id': id,
          'testo': r['testo'],
          'atteso': r['atteso'],
          'registro': r['registro'],
          'versione': r['versione'] ?? 0,
          'sistema': r['sistema'],
          'created_at': r['creata_il'],
        });
        errore.value = null;
      } on PostgrestException catch (e) {
        if (e.code != '23505') {
          // 23505 = gia' arrivata in un tentativo precedente: va solo tolta dalla coda
          errore.value = _descrivi(e);
          if (!_definitivo(e)) {
            Registro.avviso('Segnalazione non inviata, si riprova piu\' tardi', e);
            return false;
          }
          Registro.errore('Segnalazione rifiutata dal server', e);
        }
      } catch (e) {
        errore.value = messaggioErrore(e);
        if (erroreTemporaneo(e) || tipoErrore(e) == TipoErrore.sessioneScaduta) {
          // senza rete (o da riaccedere) si riprova piu' tardi, senza riempire il registro
          Registro.avviso('Segnalazione non inviata, si riprova piu\' tardi', e);
          return false;
        }
        Registro.errore('Segnalazione rifiutata dal server', e);
      }
      await db.execute('DELETE FROM segnalazioni_in_coda WHERE id = ?', [id]);
    }
    return true;
  }

  /// Testo per l'utente quando il server rifiuta o non e' ancora pronto.
  static String _descrivi(PostgrestException e) =>
      _tabellaMancante(e) ? testoServerNonPronto : messaggioErrore(e);

  /// Il server non ha (ancora) la tabella o una colonna: si aspetta, non si butta via.
  static bool _tabellaMancante(PostgrestException e) => e.code == 'PGRST204' || e.code == 'PGRST205';

  /// Esce dalla coda solo cio' che il server rifiuta per sempre (dati non validi, vincoli
  /// 22xxx/23xxx). Tutto il resto (rete, server, sessione, tabella mancante, permessi)
  /// resta in coda e si riprova piu' tardi: una segnalazione non va persa per un problema
  /// di configurazione.
  static bool _definitivo(PostgrestException e) {
    final c = e.code ?? '';
    return c.startsWith('22') || (c.startsWith('23') && c != '23505');
  }

  /// Appena la sincronizzazione torna collegata, riprova a inviare la coda.
  void riprovaQuandoTornaLaRete(Stream<SyncStatus> stati) {
    _rete ??= stati.listen((s) {
      if (s.connected && !_eraCollegato) unawaited(spedisci());
      _eraCollegato = s.connected;
    });
  }

  Future<void> chiudi() async {
    await _rete?.cancel();
    _rete = null;
  }

  /// Lo stesso contenuto, da copiare e incollare a chi aiuta (per chi preferisce
  /// l'email o la chat, o quando il server non c'e').
  static String testoDaCopiare({
    required String testo,
    String? atteso,
    bool conRegistro = true,
    int? versione,
  }) {
    final v = versione ?? versioneApp;
    return [
      'Segnalazione da Gestione Fondi ${v > 0 ? 'versione $v' : 'di sviluppo'} · $sistema',
      '',
      'Cosa è successo:',
      testo.trim(),
      if (atteso != null && atteso.trim().isNotEmpty) ...['', 'Cosa mi aspettavo:', atteso.trim()],
      if (conRegistro) ...['', '--- Registro degli errori ---', Registro.rapporto(versione: v)],
    ].join('\n');
  }

  static String _accorcia(String s, int n) => s.length <= n ? s : '${s.substring(0, n - 1)}…';
}
