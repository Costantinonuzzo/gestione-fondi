import 'package:gestione_fondi/dati/banca.dart';

/// La funzione "banca" simulata: niente rete, risposte come quelle di Enable Banking.
class PonteFinto implements PonteBanca {
  PonteFinto({DateTime Function()? orologio}) : adesso = orologio ?? DateTime.now;

  final DateTime Function() adesso;
  final elenco = <CollegamentoBanca>[];
  final richiesteDal = <DateTime>[];
  final aperti = <String>[];
  var transazioni = <Map<String, dynamic>>[];
  var saldi = <Map<String, dynamic>>[];
  ErroreBanca? errore;
  ErroreBanca? erroreElenco;
  var modalitaAttuale = ModalitaBanca.ristretta;
  ({String appId, String chiave})? credenziali;
  static const ritornoFinto = 'https://prova.supabase.co/functions/v1/banca/ritorno';

  /// Indirizzo di ritorno detto dal server (null: versione della funzione che non lo dice).
  String? ritorno = ritornoFinto;
  var _n = 0;

  @override
  Future<List<BancaDisponibile>> banche(String paese) async => const [
    BancaDisponibile('Banca Esempio', 'IT'),
    BancaDisponibile('Revolut', 'IT'),
  ];

  @override
  Future<StatoBanca> stato() async => StatoBanca(
    modalita: modalitaAttuale,
    configurato: true,
    chiavePropria: credenziali == null ? null : ChiavePropria(appId: credenziali!.appId, dal: adesso()),
    ritorno: ritorno,
  );

  @override
  Future<void> salvaCredenziali({required String appId, required String chiave}) async {
    if (!chiave.contains('PRIVATE KEY')) {
      throw const ErroreBanca('Incolla tutto il file .pem, comprese le righe BEGIN e END.', stato: 400);
    }
    credenziali = (appId: appId, chiave: chiave);
  }

  @override
  Future<void> rimuoviCredenziali() async {
    credenziali = null;
    elenco.removeWhere((c) => c.chiavePropria);
  }

  @override
  Future<List<CollegamentoBanca>> collegamenti() async {
    if (erroreElenco != null) throw erroreElenco!;
    return List.of(elenco);
  }

  @override
  Future<({String id, String url})> collega({
    required String accountId,
    required String banca,
    String paese = 'IT',
  }) async {
    final id = 'c${++_n}';
    elenco.add(
      CollegamentoBanca(
        id: id,
        spaceId: 's',
        accountId: accountId,
        banca: banca,
        stato: 'in_attesa',
        chiavePropria: credenziali != null,
      ),
    );
    aperti.add(id);
    return (id: id, url: 'https://banca.example/consenso/$id');
  }

  /// La banca ha dato il consenso: il collegamento diventa attivo.
  void consenso(String id, {List<ContoBanca> conti = const [ContoBanca(uid: 'uid-1', valuta: 'EUR')]}) {
    final i = elenco.indexWhere((c) => c.id == id);
    final c = elenco[i];
    elenco[i] = CollegamentoBanca(
      id: c.id,
      spaceId: c.spaceId,
      accountId: c.accountId,
      banca: c.banca,
      stato: 'attivo',
      conti: conti,
      contoBanca: conti.first.uid,
      validoFino: adesso().add(const Duration(days: 90)),
    );
  }

  @override
  Future<LetturaBanca> movimenti({
    required String collegamentoId,
    required DateTime dal,
    String? contoBanca,
  }) async {
    richiesteDal.add(dal);
    if (errore != null) throw errore!;
    final i = elenco.indexWhere((c) => c.id == collegamentoId);
    final c = elenco[i];
    elenco[i] = CollegamentoBanca(
      id: c.id,
      spaceId: c.spaceId,
      accountId: c.accountId,
      banca: c.banca,
      stato: c.stato,
      conti: c.conti,
      contoBanca: contoBanca ?? c.contoBanca,
      validoFino: c.validoFino,
      ultimoAggiornamento: adesso(),
    );
    return LetturaBanca(contoBanca: contoBanca ?? c.contoBanca ?? '', transazioni: transazioni, saldi: saldi);
  }

  @override
  Future<void> scollega(String collegamentoId) async => elenco.removeWhere((c) => c.id == collegamentoId);
}

Map<String, dynamic> transazione({
  required String ref,
  required String importo,
  required String data,
  bool uscita = true,
  String? controparte,
  String? info,
  String stato = 'BOOK',
}) => {
  'entry_reference': ref,
  'transaction_amount': {'currency': 'EUR', 'amount': importo},
  'credit_debit_indicator': uscita ? 'DBIT' : 'CRDT',
  'status': stato,
  'booking_date': data,
  if (controparte != null) (uscita ? 'creditor' : 'debtor'): {'name': controparte},
  'remittance_information': [?info],
};
