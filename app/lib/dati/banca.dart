import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'archivio.dart';
import 'errori.dart';
import 'registro.dart';
import 'saldi_banca.dart';

/// Un conto autorizzato dalla banca dentro un collegamento.
class ContoBanca {
  const ContoBanca({required this.uid, this.iban, this.nome, this.valuta});

  factory ContoBanca.daJson(Map<String, dynamic> j) => ContoBanca(
    uid: j['uid'] as String,
    iban: j['iban'] as String?,
    nome: j['nome'] as String?,
    valuta: j['valuta'] as String?,
  );

  final String uid;
  final String? iban;
  final String? nome;
  final String? valuta;

  String get etichetta {
    final fine = iban != null && iban!.length > 4 ? '··${iban!.substring(iban!.length - 4)}' : null;
    return [nome ?? 'Conto', ?valuta, ?fine].join(' · ');
  }
}

/// Collegamento PSD2 tra un conto dell'app e la banca.
class CollegamentoBanca {
  const CollegamentoBanca({
    required this.id,
    required this.spaceId,
    required this.accountId,
    required this.banca,
    required this.stato,
    this.paese = 'IT',
    this.conti = const [],
    this.contoBanca,
    this.validoFino,
    this.ultimoAggiornamento,
    this.errore,
    this.chiavePropria = false,
  });

  factory CollegamentoBanca.daJson(Map<String, dynamic> j) => CollegamentoBanca(
    id: j['id'] as String,
    spaceId: j['space_id'] as String,
    accountId: j['account_id'] as String,
    banca: j['banca'] as String,
    paese: (j['paese'] as String?) ?? 'IT',
    stato: j['stato'] as String,
    chiavePropria: j['chiave_propria'] == true,
    conti: [
      for (final c in (j['conti'] as List?) ?? const [])
        ContoBanca.daJson(Map<String, dynamic>.from(c as Map)),
    ],
    contoBanca: j['conto_banca'] as String?,
    validoFino: DateTime.tryParse('${j['valido_fino'] ?? ''}')?.toLocal(),
    ultimoAggiornamento: DateTime.tryParse('${j['ultimo_aggiornamento'] ?? ''}')?.toLocal(),
    errore: j['errore'] as String?,
  );

  final String id;
  final String spaceId;
  final String accountId;
  final String banca;
  final String paese;

  /// in_attesa | attivo | scaduto | errore
  final String stato;
  final List<ContoBanca> conti;
  final String? contoBanca;
  final DateTime? validoFino;
  final DateTime? ultimoAggiornamento;
  final String? errore;

  /// Fatto con l'applicazione Enable Banking dell'utente, non con quella dell'app.
  final bool chiavePropria;

  bool get attivo => stato == 'attivo';
}

/// Banca disponibile per il collegamento.
class BancaDisponibile {
  const BancaDisponibile(this.nome, this.paese, {this.logo});
  final String nome;
  final String paese;
  final String? logo;
}

/// Risposta della lettura dei movimenti.
class LetturaBanca {
  const LetturaBanca({required this.contoBanca, required this.transazioni, required this.saldi});
  final String contoBanca;
  final List<Map<String, dynamic>> transazioni;
  final List<Map<String, dynamic>> saldi;
}

/// Errore restituito dalla funzione "banca", gia' in italiano.
class ErroreBanca implements Exception {
  const ErroreBanca(this.messaggio, {this.stato = 0});
  final String messaggio;
  final int stato;

  /// La funzione non e' pubblicata o non ha ancora la chiave di Enable Banking.
  bool get nonConfigurato => stato == 503;

  /// Il consenso e' scaduto o revocato: serve ricollegare.
  bool get daRicollegare => stato == 409;

  @override
  String toString() => messaggio;
}

/// Le chiamate alla funzione "banca" su Supabase.
/// Chi puo' collegare la banca: tutti ("aperta", con il contratto di produzione di Enable
/// Banking) o solo i conti abilitati nel pannello di chi gestisce l'app ("ristretta", l'uso
/// personale gratuito). La decide il server, cosi' cambia senza una nuova versione dell'app.
enum ModalitaBanca { aperta, ristretta }

/// La propria applicazione Enable Banking di un utente, come la conosce il server.
class ChiavePropria {
  const ChiavePropria({required this.appId, this.dal});
  factory ChiavePropria.daJson(Map j) =>
      ChiavePropria(appId: '${j['app_id']}', dal: DateTime.tryParse('${j['dal'] ?? ''}')?.toLocal());
  final String appId;
  final DateTime? dal;
}

/// Cosa dice il server sul collegamento: la modalita', se c'e' una chiave con cui parlare con
/// Enable Banking, la propria applicazione dell'utente e l'indirizzo di ritorno da registrarci.
class StatoBanca {
  const StatoBanca({required this.modalita, required this.configurato, this.chiavePropria, this.ritorno});
  factory StatoBanca.daJson(Map j) => StatoBanca(
    modalita: j['modalita'] == 'aperta' ? ModalitaBanca.aperta : ModalitaBanca.ristretta,
    configurato: j['configurato'] == true,
    chiavePropria: j['chiave_propria'] is Map ? ChiavePropria.daJson(j['chiave_propria'] as Map) : null,
    ritorno: j['ritorno'] as String?,
  );

  /// Funzione non pubblicata o vecchia: si assume la modalita' ristretta.
  static const sconosciuto = StatoBanca(modalita: ModalitaBanca.ristretta, configurato: false);

  final ModalitaBanca modalita;
  final bool configurato;
  final ChiavePropria? chiavePropria;
  final String? ritorno;

  /// Per questo utente il collegamento e' su richiesta: modalita' ristretta e nessuna applicazione propria.
  bool get suRichiesta => modalita != ModalitaBanca.aperta && chiavePropria == null;
}

abstract interface class PonteBanca {
  Future<List<BancaDisponibile>> banche(String paese);
  Future<StatoBanca> stato();

  /// Salva (o sostituisce) la propria applicazione Enable Banking: il server la prova e la cifra.
  Future<void> salvaCredenziali({required String appId, required String chiave});

  /// Toglie la propria applicazione; i collegamenti fatti con lei si chiudono.
  Future<void> rimuoviCredenziali();
  Future<List<CollegamentoBanca>> collegamenti();

  /// Restituisce l'indirizzo della banca dove dare il consenso.
  Future<({String id, String url})> collega({required String accountId, required String banca, String paese});
  Future<LetturaBanca> movimenti({required String collegamentoId, required DateTime dal, String? contoBanca});
  Future<void> scollega(String collegamentoId);
}

class PonteBancaSupabase implements PonteBanca {
  PonteBancaSupabase(this.client, {this.inSfondo = false});
  final SupabaseClient client;

  /// Letture fatte ad app chiusa: la banca le conta tra le 4 giornaliere senza utente.
  final bool inSfondo;

  /// Leggere i movimenti dalla banca puo' volerci un po': piu' tempo del solito.
  static const attesaBanca = Duration(seconds: 90);

  Future<dynamic> _chiama(String via, {Map<String, dynamic>? corpo, Map<String, String>? parametri}) async {
    try {
      final r = await client.functions
          .invoke(
            'banca/$via',
            body: corpo,
            queryParameters: parametri,
            method: corpo == null ? HttpMethod.get : HttpMethod.post,
            headers: inSfondo ? const {'x-gf-sfondo': '1'} : null,
          )
          .timeout(attesaBanca);
      return r.data;
    } on FunctionsFetchException catch (e) {
      // rete assente o server irraggiungibile: stato 0
      throw ErroreBanca(messaggioErrore(e));
    } on TimeoutException catch (e) {
      throw ErroreBanca(messaggioErrore(e));
    } on FunctionException catch (e) {
      if (e.status == 404) {
        throw const ErroreBanca('La funzione "banca" non è ancora pubblicata su Supabase.', stato: 503);
      }
      throw ErroreBanca(messaggioErrore(e), stato: e.status);
    }
  }

  @override
  Future<List<BancaDisponibile>> banche(String paese) async {
    final d = await _chiama('banche', parametri: {'paese': paese}) as Map;
    return [
      for (final b in (d['banche'] as List? ?? const []))
        BancaDisponibile('${b['nome']}', '${b['paese']}', logo: b['logo'] as String?),
    ];
  }

  @override
  Future<StatoBanca> stato() async {
    try {
      return StatoBanca.daJson(await _chiama('stato') as Map);
    } on ErroreBanca catch (e) {
      // funzione non pubblicata, o versione vecchia senza "stato": vale la modalita' ristretta
      if (e.stato == 503 || e.stato == 404) return StatoBanca.sconosciuto;
      rethrow;
    }
  }

  @override
  Future<void> salvaCredenziali({required String appId, required String chiave}) =>
      _chiama('credenziali', corpo: {'app_id': appId, 'chiave': chiave});

  @override
  Future<void> rimuoviCredenziali() => _chiama('rimuovi_credenziali', corpo: const {});

  @override
  Future<List<CollegamentoBanca>> collegamenti() async {
    final d = await _chiama('collegamenti') as Map;
    return [
      for (final c in (d['collegamenti'] as List? ?? const []))
        CollegamentoBanca.daJson(Map<String, dynamic>.from(c as Map)),
    ];
  }

  @override
  Future<({String id, String url})> collega({
    required String accountId,
    required String banca,
    String paese = 'IT',
  }) async {
    final d =
        await _chiama('collega', corpo: {'account_id': accountId, 'banca': banca, 'paese': paese}) as Map;
    return (id: '${d['collegamento_id']}', url: '${d['url']}');
  }

  @override
  Future<LetturaBanca> movimenti({
    required String collegamentoId,
    required DateTime dal,
    String? contoBanca,
  }) async {
    final d = await _chiama(
      'movimenti',
      corpo: {'collegamento_id': collegamentoId, 'dal': _giorno(dal), 'conto_banca': ?contoBanca},
    ) as Map;
    List<Map<String, dynamic>> elenco(Object? x) => [
      for (final t in (x as List? ?? const [])) Map<String, dynamic>.from(t as Map),
    ];
    return LetturaBanca(
      contoBanca: '${d['conto_banca']}',
      transazioni: elenco(d['transazioni']),
      saldi: elenco(d['saldi']),
    );
  }

  @override
  Future<void> scollega(String collegamentoId) =>
      _chiama('scollega', corpo: {'collegamento_id': collegamentoId});
}

String _giorno(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Esito dell'aggiornamento di un collegamento.
class AggiornamentoBanca {
  const AggiornamentoBanca(this.collegamento, {this.salvataggio, this.errore, this.saldo});
  final CollegamentoBanca collegamento;
  final EsitoSalvataggio? salvataggio;
  final ErroreBanca? errore;

  /// Il saldo della banca messo a confronto con l'app (null se la banca non lo da').
  final SaldoBancaConto? saldo;
}

/// Porta nell'app i movimenti dei conti collegati alla banca.
class SincronizzatoreBanca {
  SincronizzatoreBanca(this.archivio, this.ponte, {DateTime Function()? orologio})
    : _adesso = orologio ?? DateTime.now;

  final Archivio archivio;
  final PonteBanca ponte;
  final DateTime Function() _adesso;

  /// Ogni quanto aggiornare da soli all'apertura dell'app.
  static const intervallo = Duration(hours: 4);

  /// Collegamenti noti dall'ultima lettura (null finche' non si e' letto).
  final collegamenti = ValueNotifier<List<CollegamentoBanca>?>(null);

  /// Esiti dell'ultimo aggiornamento, per collegamento.
  final esiti = ValueNotifier<Map<String, AggiornamentoBanca>>(const {});

  /// Cosa dice il server (null finche' non si e' letto).
  final stato = ValueNotifier<StatoBanca?>(null);

  /// Rilegge lo stato; se il server non risponde resta quello noto: e' solo un'informazione.
  Future<StatoBanca?> caricaStato() async {
    try {
      return stato.value = await ponte.stato();
    } on ErroreBanca catch (_) {
      return stato.value;
    }
  }

  Future<List<CollegamentoBanca>> ricarica() async {
    final elenco = await ponte.collegamenti();
    collegamenti.value = elenco;
    return elenco;
  }

  /// Legge i movimenti nuovi di un collegamento attivo e li salva.
  Future<AggiornamentoBanca> aggiorna(CollegamentoBanca c, {String? contoBanca}) async {
    AggiornamentoBanca esito;
    try {
      final info = await archivio.db.getOptional(
        '''
        SELECT s.tipo AS tipo_spazio,
               (SELECT MAX(t.data) FROM transactions t
                 WHERE t.account_id = a.id AND t.deleted_at IS NULL) AS ultimo,
               (SELECT MIN(t.data) FROM transactions t
                 WHERE t.account_id = a.id AND t.deleted_at IS NULL
                   AND t.import_hash LIKE '$prefissoInAttesa%') AS prima_attesa
        FROM accounts a JOIN spaces s ON s.id = a.space_id
        WHERE a.id = ? AND a.deleted_at IS NULL
        ''',
        [c.accountId],
      );
      if (info == null) {
        throw const ErroreBanca('Il conto collegato non esiste più nell\'app: scollega la banca');
      }
      final oggi = _adesso();
      // cambiando conto della banca si riparte dallo storico, senza doppioni
      final cambioConto = contoBanca != null && contoBanca != c.contoBanca;
      var dal = dataInizioLettura(
        oggi: oggi,
        ultimoAggiornamento: cambioConto ? null : c.ultimoAggiornamento,
        ultimoMovimento: DateTime.tryParse('${info['ultimo'] ?? ''}'),
      );
      // si rilegge almeno dalla voce in attesa piu' vecchia, per sapere se e' stata
      // contabilizzata o se e' sparita (entro lo storico che la banca fornisce)
      final attesa = DateTime.tryParse('${info['prima_attesa'] ?? ''}');
      if (attesa != null && attesa.isBefore(dal)) {
        final minimo = dataInizioLettura(oggi: oggi);
        dal = attesa.isBefore(minimo) ? minimo : attesa;
      }
      final lettura = await ponte.movimenti(collegamentoId: c.id, dal: dal, contoBanca: contoBanca);
      final (movimenti, attese) = _movimenti(lettura, personale: info['tipo_spazio'] == 'personale');
      // le voci in attesa diventano movimenti che contano subito, come su Revolut;
      // il saldo di partenza si calcola sui soli contabilizzati, poi si aggiungono loro
      final inAttesa = leggiInAttesa(lettura.transazioni);
      final salvataggio = await archivio.importaDaBanca(
        esito: movimenti,
        inAttesa: attese,
        accountId: c.accountId,
        nomeBanca: c.banca,
        saldoBancaCent: saldoContabileBanca(lettura.saldi, inAttesa),
        oggi: oggi,
      );
      final saldo = await archivio.saldiBanca.registra(
        accountId: c.accountId,
        saldi: lettura.saldi,
        inAttesa: inAttesa,
        oggi: oggi,
      );
      esito = AggiornamentoBanca(c, salvataggio: salvataggio, saldo: saldo);
    } on ErroreBanca catch (e) {
      esito = AggiornamentoBanca(c, errore: e);
    } catch (e) {
      esito = AggiornamentoBanca(c, errore: ErroreBanca('$e'));
    }
    esiti.value = {...esiti.value, c.id: esito};
    return esito;
  }

  /// I movimenti contabilizzati e quelli in attesa della lettura.
  (EsitoImportRevolut, EsitoImportRevolut) _movimenti(LetturaBanca lettura, {required bool personale}) {
    final movimenti = leggiMovimentiBanca(lettura.transazioni);
    final attese = leggiMovimentiInAttesa(lettura.transazioni);
    if (!personale) return (movimenti, attese);
    // da un conto personale, i trasferimenti col conto cointestato sono giroconti
    final cointestati = {
      for (final m in [...movimenti.movimenti, ...attese.movimenti])
        if (m.probabileContoCointestato && m.controparte != null) m.controparte!,
    };
    return cointestati.isEmpty
        ? (movimenti, attese)
        : (
            leggiMovimentiBanca(lettura.transazioni, contiPropri: cointestati),
            leggiMovimentiInAttesa(lettura.transazioni, contiPropri: cointestati),
          );
  }

  /// Primo giorno che la banca fornisce (gli ultimi 89 giorni).
  DateTime get inizioStorico => dataInizioLettura(oggi: _adesso());

  /// Toglie i movimenti importati dall'estratto conto nel conto di [c] e li
  /// sostituisce con quelli della banca degli ultimi 89 giorni. Con [tutto]
  /// toglie anche i movimenti dell'estratto piu' vecchi, che la banca non da'.
  /// Se la banca non risponde non si toglie nulla.
  Future<EsitoSostituzione> sostituisciEstratto(CollegamentoBanca c, {required bool tutto}) async {
    if (!c.attivo) {
      throw const ErroreBanca('Il collegamento non è attivo: ricollega la banca', stato: 409);
    }
    final info = await archivio.db.getOptional(
      'SELECT s.tipo FROM accounts a JOIN spaces s ON s.id = a.space_id WHERE a.id = ? AND a.deleted_at IS NULL',
      [c.accountId],
    );
    if (info == null) {
      throw const ErroreBanca('Il conto collegato non esiste più nell\'app: scollega la banca');
    }
    final oggi = _adesso();
    final dal = dataInizioLettura(oggi: oggi);
    final lettura = await ponte.movimenti(collegamentoId: c.id, dal: dal, contoBanca: c.contoBanca);
    final inAttesa = leggiInAttesa(lettura.transazioni);
    final (movimenti, attese) = _movimenti(lettura, personale: info['tipo'] == 'personale');
    final esito = await archivio.sostituisciEstratto(
      accountId: c.accountId,
      esito: movimenti,
      inAttesa: attese,
      nomeBanca: c.banca,
      dal: dal,
      tutto: tutto,
      saldoBancaCent: saldoContabileBanca(lettura.saldi, inAttesa),
      oggi: oggi,
    );
    final saldo = await archivio.saldiBanca.registra(
      accountId: c.accountId,
      saldi: lettura.saldi,
      inAttesa: inAttesa,
      oggi: oggi,
    );
    esiti.value = {...esiti.value, c.id: AggiornamentoBanca(c, salvataggio: esito.salvataggio, saldo: saldo)};
    try {
      await ricarica();
    } on ErroreBanca catch (_) {
      // l'elenco si ricarica alla prossima apertura
    }
    return esito;
  }

  /// Aggiorna i collegamenti attivi; con [forza] anche quelli letti da poco.
  /// [ogni]: quanto tempo deve essere passato dall'ultima lettura (di default [intervallo]).
  Future<List<AggiornamentoBanca>> aggiornaTutti({bool forza = false, Duration? ogni}) async {
    final elenco = await ricarica();
    final risultati = <AggiornamentoBanca>[];
    final adesso = _adesso();
    for (final c in elenco.where((c) => c.attivo)) {
      final ultimo = c.ultimoAggiornamento;
      if (!forza && ultimo != null && adesso.difference(ultimo) < (ogni ?? intervallo)) continue;
      risultati.add(await aggiorna(c));
    }
    if (risultati.isNotEmpty) await ricarica();
    return risultati;
  }

  /// All'apertura dell'app: aggiorna in silenzio, senza bloccare nulla.
  Future<void> avvia() async {
    try {
      await aggiornaTutti();
    } catch (e) {
      Registro.errore('Aggiornamento dalla banca non riuscito', e);
    }
  }
}
