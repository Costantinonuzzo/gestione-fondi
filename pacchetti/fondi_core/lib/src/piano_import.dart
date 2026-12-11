/// Trasforma un estratto conto letto in righe pronte per il database
/// (tabelle transactions e transaction_splits), senza dipendere dal database.
library;

import 'package:uuid/uuid.dart';

import 'regole.dart';
import 'sottoconti.dart';
import 'revolut.dart';

const _uuid = Uuid();

/// Namespace degli id stabili delle categorie di sistema (uguale a
/// strumenti/genera_seed_categorie.py).
const namespaceCategorie = '6f1c2b3a-9d4e-4f5a-8b7c-1d2e3f4a5b6c';

/// Id della categoria di sistema con questa chiave, es. 'spesa.altro.varie.da_categorizzare'.
String idCategoria(String chiave) => _uuid.v5(namespaceCategorie, chiave);

/// Chiavi delle categorie usate quando l'utente non ha ancora categorizzato.
abstract final class CategoriePredefinite {
  static const daCategorizzare = 'spesa.altro.varie.da_categorizzare';
  static const entrataVaria = 'entrata.personale.varie.varie';
  static const canoneConto = 'spesa.finanza.costi_bancari.canone_conto';
  static const commissioniBonifico = 'spesa.finanza.costi_bancari.commissioni_bonifico';
  static const commissioniPrelievo = 'spesa.finanza.costi_bancari.commissioni_prelievo';
  static const commissioniCambio = 'spesa.finanza.costi_bancari.commissioni_cambio_valuta';
}

/// Conto di destinazione di un import: dove finisce ogni prodotto Revolut.
class DestinazioneConto {
  const DestinazioneConto({required this.accountId, required this.spaceId});
  final String accountId;
  final String spaceId;
}

class RigaMovimento {
  RigaMovimento(this.valori, this.split);

  /// Colonne della tabella transactions.
  final Map<String, Object?> valori;

  /// Righe di transaction_splits (vuota per i giroconti).
  final List<Map<String, Object?>> split;
}

class PianoImport {
  PianoImport(this.batch, this.movimenti, this.giaPresenti, this.senzaConto,
      {this.categorizzatiDaRegole = 0});

  /// Riga della tabella import_batches, una per conto coinvolto.
  final List<Map<String, Object?>> batch;
  final List<RigaMovimento> movimenti;

  /// Movimenti saltati perche' gia' importati in precedenza.
  final int giaPresenti;

  /// Movimenti saltati perche' il loro prodotto non ha un conto di destinazione.
  final int senzaConto;

  /// Movimenti a cui una regola ha gia' dato la categoria.
  final int categorizzatiDaRegole;
}

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String chiaveCategoriaPredefinita(MovimentoProposto m) {
  if (m.eCommissione) {
    final t = m.riga.tipoRevolut;
    if (t == 'EXCHANGE') return CategoriePredefinite.commissioniCambio;
    if (t == 'ATM') return CategoriePredefinite.commissioniPrelievo;
    if (m.descrizione.toLowerCase().contains('canone')) return CategoriePredefinite.canoneConto;
    return CategoriePredefinite.commissioniBonifico;
  }
  if (m.tipo == TipoMovimento.entrata) return CategoriePredefinite.entrataVaria;
  return CategoriePredefinite.daCategorizzare;
}

/// Prepara l'import.
///
/// [destinazioni]: conto di destinazione per ogni prodotto Revolut.
/// [hashEsistenti]: import_hash gia' presenti nei conti di destinazione.
/// [utenteId]: chi sta importando (created_by, e pagato_da sui conti personali).
/// [contiPersonali]: account_id dei conti personali dell'utente.
/// [regole]: regole di categorizzazione visibili all'utente.
PianoImport pianificaImport({
  required EsitoImportRevolut esito,
  required Map<ProdottoRevolut, DestinazioneConto> destinazioni,
  required Set<String> hashEsistenti,
  required String utenteId,
  required String nomeFile,
  Set<String> contiPersonali = const {},
  Iterable<Regola> regole = const [],
  String Function()? nuovoId,
  String formato = 'revolut_csv',
  Map<String, String> contantiPerSpazio = const {},
  Iterable<Sottoconto> sottoconti = const [],
  Iterable<RegolaSottoconto> regoleSottoconti = const [],
}) {
  final id = nuovoId ?? () => _uuid.v4();
  // un sottoconto che riceve gia' i suoi movimenti da questo import non va riempito due volte
  final importati = {for (final d in destinazioni.values) d.accountId};
  final daRiempire = [
    for (final s in sottoconti)
      if (!importati.contains(s.accountId)) s
  ];
  final batchPerConto = <String, Map<String, Object?>>{};
  final movimenti = <RigaMovimento>[];
  var giaPresenti = 0, senzaConto = 0, daRegole = 0;

  for (final m in esito.movimenti) {
    final dest = destinazioni[m.riga.prodottoNormalizzato];
    if (dest == null) {
      senzaConto++;
      continue;
    }
    if (hashEsistenti.contains(m.importHash)) {
      giaPresenti++;
      continue;
    }
    final batch = batchPerConto.putIfAbsent(
        dest.accountId,
        () => {
              'id': id(),
              'space_id': dest.spaceId,
              'account_id': dest.accountId,
              'formato': formato,
              'nome_file': nomeFile,
              'righe_lette': esito.righeLette,
              'importati': 0,
              'duplicati': 0,
              'scartati': esito.scartate.length,
              'created_by': utenteId,
            });
    batch['importati'] = (batch['importati'] as int) + 1;

    final txId = id();
    // prelievo al bancomat con un conto Contanti nello stesso spazio: i soldi
    // passano dal conto ai contanti, quindi e' un giroconto con le due gambe
    final contanti = !m.eCommissione && m.riga.tipoRevolut == 'ATM' && m.importoCent < 0
        ? contantiPerSpazio[dest.spaceId]
        : null;
    // trasferimento col conto deposito o col salvadanaio, che la banca non fa leggere
    final sottoconto = contanti != null || m.eCommissione
        ? null
        : sottocontoDelMovimento(
            accountId: dest.accountId,
            data: m.data,
            descrizione: m.descrizione,
            controparte: m.controparte,
            sottoconti: daRiempire,
            regole: regoleSottoconti,
          );
    final tipo = contanti != null || sottoconto != null ? TipoMovimento.giroconto : m.tipo;
    final valori = <String, Object?>{
      'id': txId,
      'space_id': dest.spaceId,
      'account_id': dest.accountId,
      'tipo': tipo.name,
      'stato': 'registrato',
      'data': _data(m.data),
      'importo_cent': m.importoCent,
      'valuta': m.valuta,
      // TODO(cambi): convertire con i tassi BCE quando arrivano conti in altre valute.
      'importo_eur_cent': m.importoCent,
      'descrizione': m.eCommissione ? m.descrizione : (m.controparte ?? m.descrizione),
      'note':
          !m.eCommissione && m.controparte != null && m.controparte != m.descrizione ? m.descrizione : null,
      'pagato_da': contiPersonali.contains(dest.accountId) ? utenteId : null,
      'import_hash': m.importHash,
      'import_batch_id': batch['id'],
      'created_by': utenteId,
    };
    var categoria = idCategoria(chiaveCategoriaPredefinita(m));
    if (!m.eCommissione && tipo != TipoMovimento.giroconto) {
      final regola = scegliRegola(
        regole,
        spaceId: dest.spaceId,
        tipoMovimento: m.tipo.name,
        descrizione: valori['descrizione'] as String,
        note: valori['note'] as String?,
        accountId: dest.accountId,
      );
      if (regola != null) {
        categoria = regola.categoryId;
        daRegole++;
      }
    }
    final split = tipo == TipoMovimento.giroconto
        ? const <Map<String, Object?>>[]
        : [
            {
              'id': id(),
              'space_id': dest.spaceId,
              'transaction_id': txId,
              'category_id': categoria,
              'importo_cent': m.importoCent,
            }
          ];
    movimenti.add(RigaMovimento(valori, split));
    if (contanti != null) {
      final giroconto = id();
      valori['giroconto_id'] = giroconto;
      // l'altra gamma non ha impronta ne' import: rileggere l'estratto non la duplica
      // (il prelievo viene saltato come gia' presente) e "Sostituisci l'estratto" non la tocca
      movimenti.add(RigaMovimento({
        'id': id(),
        'space_id': dest.spaceId,
        'account_id': contanti,
        'tipo': TipoMovimento.giroconto.name,
        'stato': 'registrato',
        'data': _data(m.data),
        'importo_cent': -m.importoCent,
        'valuta': m.valuta,
        'importo_eur_cent': -m.importoCent,
        'descrizione': 'Prelievo: ${valori['descrizione']}',
        'giroconto_id': giroconto,
        'pagato_da': valori['pagato_da'],
        'created_by': utenteId,
      }, const []));
    }
    if (sottoconto != null) {
      final giroconto = id();
      valori['giroconto_id'] = giroconto;
      movimenti.add(RigaMovimento({
        'id': id(),
        'space_id': sottoconto.spaceId,
        'account_id': sottoconto.accountId,
        'tipo': TipoMovimento.giroconto.name,
        'stato': 'registrato',
        'data': _data(m.data),
        'importo_cent': -m.importoCent,
        'valuta': m.valuta,
        'importo_eur_cent': -m.importoCent,
        'descrizione': valori['descrizione'],
        'note': valori['note'],
        'giroconto_id': giroconto,
        'pagato_da': sottoconto.personale ? utenteId : null,
        'created_by': utenteId,
      }, const []));
    }
  }
  for (final b in batchPerConto.values) {
    b['duplicati'] = giaPresenti;
  }
  return PianoImport(batchPerConto.values.toList(), movimenti, giaPresenti, senzaConto,
      categorizzatiDaRegole: daRegole);
}

/// Saldo del conto prima del primo movimento dell'estratto.
class SaldoPartenza {
  const SaldoPartenza(this.data, this.saldoCent);

  /// Data dalla quale contare i movimenti (la piu' vecchia dell'estratto).
  final DateTime data;
  final int saldoCent;

  String get dataTesto => _data(data);
}

/// Ricava dall'estratto il saldo di partenza di un prodotto Revolut, cosi' che
/// saldo di partenza + movimenti importati = saldo indicato dalla banca.
/// Restituisce null se l'estratto non ha la colonna del saldo per quel prodotto.
SaldoPartenza? saldoPartenza(EsitoImportRevolut esito, ProdottoRevolut prodotto) {
  final righe = {
    for (final m in esito.movimenti)
      if (m.riga.prodottoNormalizzato == prodotto) m.riga.numeroRiga: m.riga,
  }.values.toList();
  if (righe.isEmpty) return null;
  final conSaldo = righe.where((r) => r.saldoCent != null).toList()
    ..sort((a, b) {
      final c = (a.dataCompletamento ?? a.dataInizio).compareTo(b.dataCompletamento ?? b.dataInizio);
      return c != 0 ? c : a.numeroRiga.compareTo(b.numeroRiga);
    });
  if (conSaldo.isEmpty) return null;
  final prima = conSaldo.first;
  final dataMinima = righe.map((r) => r.dataInizio).reduce((a, b) => a.isBefore(b) ? a : b);
  return SaldoPartenza(
    DateTime(dataMinima.year, dataMinima.month, dataMinima.day),
    prima.saldoCent! - (prima.importoCent - prima.commissioneCent),
  );
}
