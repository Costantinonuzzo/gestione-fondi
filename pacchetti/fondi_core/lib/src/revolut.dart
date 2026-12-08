/// Import dell'estratto conto Revolut (CSV esportato dall'app).
///
/// Colonne riconosciute per nome, in qualsiasi ordine.
/// Export in inglese: Type, Product, Started Date, Completed Date, Description,
/// Amount, Fee, Currency, State, Balance.
/// Export in italiano (verificato su un estratto reale, dicembre 2026): Tipo,
/// Prodotto, Data di inizio, Data di completamento, Descrizione, Importo, Costo,
/// Valuta, State, Saldo; stato "COMPLETATO"; prodotti "Attuale" e "Risparmi".
/// Saldo dopo la riga = saldo precedente + Importo - Costo.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'csv.dart';
import 'denaro.dart';
import 'estratto_generico.dart' show importoDaCella, leggiDataEstratto;

/// Tipo di movimento proposto per l'app (corrisponde all'enum del database).
enum TipoMovimento { uscita, entrata, giroconto, rimborso }

/// Motivo per cui una riga non viene importata.
enum MotivoScarto { nonCompletato, importoZero, rigaNonValida }

class RigaRevolut {
  RigaRevolut({
    required this.numeroRiga,
    required this.tipoRevolut,
    required this.prodotto,
    required this.dataInizio,
    required this.dataCompletamento,
    required this.descrizione,
    required this.importoCent,
    required this.commissioneCent,
    required this.valuta,
    required this.stato,
    required this.saldoCent,
  });

  final int numeroRiga;

  /// Tipo normalizzato in inglese (CARD_PAYMENT, TOPUP, TRANSFER, EXCHANGE, FEE, ...),
  /// anche quando l'estratto e' in italiano ("Pagamento con carta" -> CARD_PAYMENT).
  final String tipoRevolut;

  /// Prodotto come scritto nel file (es. "Current", "Attuale", "Risparmi").
  final String prodotto;

  ProdottoRevolut get prodottoNormalizzato => normalizzaProdotto(prodotto);
  final DateTime dataInizio;
  final DateTime? dataCompletamento;
  final String descrizione;
  final int importoCent;
  final int commissioneCent; // sempre >= 0
  final String valuta;
  final String stato; // COMPLETED, PENDING, REVERTED, DECLINED, ...
  final int? saldoCent;
}

class MovimentoProposto {
  MovimentoProposto({
    required this.riga,
    required this.tipo,
    required this.data,
    required this.importoCent,
    required this.valuta,
    required this.descrizione,
    required this.importHash,
    this.eCommissione = false,
    this.versoSalvadanaio = false,
    this.controparte,
    this.contoProprioCollegato,
    this.probabileContoCointestato = false,
  });

  final RigaRevolut riga;
  final TipoMovimento tipo;
  final DateTime data; // data contabile = data di inizio
  final int importoCent; // con segno: negativo = esce dal conto
  final String valuta;
  final String descrizione;
  final String importHash; // stabile: re-importare lo stesso file non crea doppioni
  final bool eCommissione;
  final bool versoSalvadanaio;

  /// Esercente o persona dall'altra parte del movimento, se riconoscibile.
  final String? controparte;

  /// Nome del conto proprio coinvolto (es. il cointestato): il movimento e' un giroconto.
  final String? contoProprioCollegato;

  /// La controparte ha due titolari ("A & B"): probabilmente un conto cointestato.
  final bool probabileContoCointestato;
}

class RigaScartata {
  RigaScartata(this.numeroRiga, this.motivo, this.dettaglio);
  final int numeroRiga;
  final MotivoScarto motivo;
  final String dettaglio;
}

class EsitoImportRevolut {
  EsitoImportRevolut(this.movimenti, this.scartate, this.righeLette);
  final List<MovimentoProposto> movimenti;
  final List<RigaScartata> scartate;
  final int righeLette;

  /// Movimenti il cui hash e' gia' presente (es. importati in precedenza).
  List<MovimentoProposto> nuovi(Set<String> hashGiaPresenti) =>
      movimenti.where((m) => !hashGiaPresenti.contains(m.importHash)).toList();
}

class FormatoRevolutNonRiconosciuto implements Exception {
  FormatoRevolutNonRiconosciuto(this.colonneMancanti);
  final List<String> colonneMancanti;
  @override
  String toString() =>
      'Il file non sembra un estratto conto Revolut: mancano le colonne ${colonneMancanti.join(', ')}';
}

/// Prodotto Revolut da cui proviene la riga: l'app lo importa in conti distinti.
enum ProdottoRevolut { corrente, risparmi, deposito, altro }

ProdottoRevolut normalizzaProdotto(String prodotto) {
  switch (prodotto.trim().toLowerCase()) {
    case 'current':
    case 'attuale':
    case 'corrente':
      return ProdottoRevolut.corrente;
    case 'savings':
    case 'risparmi':
    case 'pocket':
    case 'salvadanaio':
      return ProdottoRevolut.risparmi;
    case 'deposit':
    case 'deposito':
      return ProdottoRevolut.deposito;
    default:
      return ProdottoRevolut.altro;
  }
}

const _alias = <String, List<String>>{
  'type': ['type', 'tipo'],
  'product': ['product', 'prodotto'],
  'started': ['started date', 'data di inizio', 'data inizio'],
  'completed': ['completed date', 'data di completamento', 'data completamento'],
  'description': ['description', 'descrizione'],
  'amount': ['amount', 'importo'],
  'fee': ['fee', 'costo', 'commissione', 'tariffa'],
  'currency': ['currency', 'valuta'],
  'state': ['state', 'stato'],
  'balance': ['balance', 'saldo'],
};
const _obbligatorie = ['started', 'description', 'amount', 'currency'];

/// Tipi dell'estratto in italiano -> codici inglesi usati dall'export in inglese.
const _tipiItaliani = <String, String>{
  'pagamento con carta': 'CARD_PAYMENT',
  'pagamento': 'TRANSFER',
  'trasferimento': 'TRANSFER',
  'bonifico': 'TRANSFER',
  'ricarica': 'TOPUP',
  'addebita': 'FEE',
  'addebito': 'FEE',
  'commissione': 'FEE',
  'chargeback su carta': 'CARD_CHARGEBACK',
  'rimborso carta': 'CARD_REFUND',
  'rimborso su carta': 'CARD_REFUND',
  'rimborso': 'REFUND',
  'cambio': 'EXCHANGE',
  'cambio valuta': 'EXCHANGE',
  'prelievo bancomat': 'ATM',
  'prelievo atm': 'ATM',
  'atm': 'ATM',
  'interessi': 'INTEREST',
  'cashback': 'CASHBACK',
  'premio': 'REWARD',
};

String normalizzaTipo(String tipo) {
  final t = tipo.trim();
  return _tipiItaliani[t.toLowerCase()] ?? t.toUpperCase().replaceAll(' ', '_');
}

const _statiCompletati = {'COMPLETED', 'COMPLETATO', 'COMPLETATA'};

/// Legge un estratto conto Revolut (CSV, in inglese o in italiano).
///
/// [contiPropri]: nomi delle controparti che sono conti dell'utente (es. il
/// conto cointestato "MARIO ROSSI & ANNA BIANCHI"): i trasferimenti verso o da
/// questi conti diventano giroconti, non spese o entrate.
EsitoImportRevolut leggiEstrattoRevolut(String testoCsv, {Iterable<String> contiPropri = const []}) =>
    leggiRigheRevolut(leggiCsv(testoCsv), contiPropri: contiPropri);

/// Come [leggiEstrattoRevolut], dalle righe gia' lette (CSV o foglio Excel).
EsitoImportRevolut leggiRigheRevolut(List<List<String>> righe, {Iterable<String> contiPropri = const []}) {
  if (righe.isEmpty) throw FormatoRevolutNonRiconosciuto(_obbligatorie);

  final intestazione = righe.first.map((c) => c.trim().toLowerCase()).toList();
  final indici = <String, int>{};
  _alias.forEach((chiave, nomi) {
    final i = intestazione.indexWhere(nomi.contains);
    if (i >= 0) indici[chiave] = i;
  });
  final mancanti = _obbligatorie.where((k) => !indici.containsKey(k)).toList();
  if (mancanti.isNotEmpty) throw FormatoRevolutNonRiconosciuto(mancanti);

  final propri = {for (final c in contiPropri) _normalizzaNome(c): c};

  String campo(List<String> r, String k) {
    final i = indici[k];
    return (i == null || i >= r.length) ? '' : r[i].trim();
  }

  final movimenti = <MovimentoProposto>[];
  final scartate = <RigaScartata>[];
  final occorrenze = <String, int>{};

  for (var n = 1; n < righe.length; n++) {
    final r = righe[n];
    final numero = n + 1; // numero di riga nel file, intestazione = 1
    RigaRevolut riga;
    try {
      final saldo = campo(r, 'balance');
      final fee = campo(r, 'fee');
      final completata = campo(r, 'completed');
      riga = RigaRevolut(
        numeroRiga: numero,
        tipoRevolut: normalizzaTipo(campo(r, 'type')),
        prodotto: campo(r, 'product'),
        dataInizio: leggiDataRevolut(campo(r, 'started')),
        dataCompletamento: completata.isEmpty ? null : leggiDataRevolut(completata),
        descrizione: campo(r, 'description'),
        importoCent: _importo(campo(r, 'amount')),
        commissioneCent: fee.isEmpty ? 0 : _importo(fee).abs(),
        valuta: campo(r, 'currency').toUpperCase(),
        stato: campo(r, 'state').toUpperCase(),
        saldoCent: saldo.isEmpty ? null : _importo(saldo),
      );
    } on FormatException catch (e) {
      scartate.add(RigaScartata(numero, MotivoScarto.rigaNonValida, e.message));
      continue;
    }

    if (riga.stato.isNotEmpty && !_statiCompletati.contains(riga.stato)) {
      scartate.add(RigaScartata(numero, MotivoScarto.nonCompletato, riga.stato));
      continue;
    }
    if (riga.importoCent == 0 && riga.commissioneCent == 0) {
      scartate.add(RigaScartata(numero, MotivoScarto.importoZero, riga.descrizione));
      continue;
    }

    String hash(String parte) {
      final base = [
        riga.dataInizio.toIso8601String(),
        riga.descrizione,
        riga.importoCent,
        riga.commissioneCent,
        riga.valuta,
        riga.saldoCent ?? '',
        riga.prodottoNormalizzato.name,
        riga.tipoRevolut,
        parte,
      ].join('|');
      final volte = occorrenze.update(base, (v) => v + 1, ifAbsent: () => 1);
      return sha256.convert(utf8.encode('$base|$volte')).toString().substring(0, 32);
    }

    if (riga.importoCent != 0) {
      final controparte = estraiControparte(riga);
      final collegato = controparte == null ? null : propri[_normalizzaNome(controparte)];
      final salvadanaio = _eSalvadanaio(riga);
      final tipo = (collegato != null || salvadanaio) ? TipoMovimento.giroconto : _tipoMovimento(riga);
      movimenti.add(MovimentoProposto(
        riga: riga,
        tipo: tipo,
        data: riga.dataInizio,
        importoCent: riga.importoCent,
        valuta: riga.valuta,
        descrizione: riga.descrizione,
        importHash: hash('movimento'),
        versoSalvadanaio: salvadanaio,
        controparte: controparte,
        contoProprioCollegato: collegato,
        probabileContoCointestato: controparte != null && controparte.contains(' & '),
      ));
    }
    if (riga.commissioneCent != 0) {
      movimenti.add(MovimentoProposto(
        riga: riga,
        tipo: TipoMovimento.uscita,
        data: riga.dataInizio,
        importoCent: -riga.commissioneCent,
        valuta: riga.valuta,
        descrizione: riga.importoCent == 0 ? riga.descrizione : 'Commissione Revolut: ${riga.descrizione}',
        importHash: hash('commissione'),
        eCommissione: true,
        controparte: 'Revolut',
      ));
    }
  }
  return EsitoImportRevolut(movimenti, scartate, righe.length - 1);
}

TipoMovimento _tipoMovimento(RigaRevolut r) {
  final t = r.tipoRevolut;
  if (t == 'EXCHANGE') return TipoMovimento.giroconto;
  if (t == 'CARD_REFUND' || t == 'REFUND' || t == 'CARD_CHARGEBACK') return TipoMovimento.rimborso;
  return r.importoCent < 0 ? TipoMovimento.uscita : TipoMovimento.entrata;
}

/// Spostamento tra conto principale e salvadanaio (Pocket/Vault/Risparmi).
/// Un pagamento a una persona fatto dal salvadanaio resta una spesa normale.
bool _eSalvadanaio(RigaRevolut r) {
  final d = r.descrizione;
  if (RegExp(r'\b(pocket|vault|salvadanaio)\b', caseSensitive: false).hasMatch(d)) return true;
  return r.prodottoNormalizzato == ProdottoRevolut.risparmi &&
      RegExp(r'\b(current|attuale|conto principale)\b', caseSensitive: false).hasMatch(d);
}

final _modelliControparte = <RegExp>[
  RegExp(r'^Pagamento a favore di (.+)$', caseSensitive: false),
  RegExp(r'^Pagamento da parte di (.+)$', caseSensitive: false),
  RegExp(r'^Pagamento da (.+)$', caseSensitive: false),
  RegExp(r'^Bonifico (?:a|da) (.+)$', caseSensitive: false),
  RegExp(r'^Rimborso da (.+)$', caseSensitive: false),
  RegExp(r'^Payment from (.+)$', caseSensitive: false),
  RegExp(r'^Transfer (?:to|from) (.+)$', caseSensitive: false),
  RegExp(r'^To (.+)$', caseSensitive: false),
  RegExp(r'^From (.+)$', caseSensitive: false),
];

/// Ricava la controparte dalla descrizione: la persona o il conto per i
/// trasferimenti, l'esercente per i pagamenti con carta.
String? estraiControparte(RigaRevolut r) {
  final d = r.descrizione.trim();
  if (d.isEmpty) return null;
  for (final m in _modelliControparte) {
    final trovato = m.firstMatch(d);
    if (trovato != null) return trovato[1]!.trim();
  }
  if (r.tipoRevolut == 'CARD_PAYMENT' || r.tipoRevolut == 'ATM') return d;
  return null;
}

String _normalizzaNome(String nome) => nome.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// Importo di una cella, anche nel formato numerico di Excel.
int _importo(String testo) => importoDaCella(testo) ?? centesimiDaTesto(testo);

/// Date Revolut: `2026-11-03 12:34:56`, `2026-11-03`, `03/11/2026 12:34`, `03/11/2026`,
/// o il numero seriale di Excel.
DateTime leggiDataRevolut(String testo) {
  final t = testo.trim();
  if (RegExp(r'^\d{5}(\.\d+)?$').hasMatch(t)) {
    final d = leggiDataEstratto(t);
    if (d != null) return d;
  }
  final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?$').firstMatch(t);
  if (iso != null) {
    return DateTime(int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!), int.parse(iso[4] ?? '0'),
        int.parse(iso[5] ?? '0'), int.parse(iso[6] ?? '0'));
  }
  final it = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})(?:[ ,]+(\d{1,2}):(\d{2})(?::(\d{2}))?)?$').firstMatch(t);
  if (it != null) {
    return DateTime(int.parse(it[3]!), int.parse(it[2]!), int.parse(it[1]!), int.parse(it[4] ?? '0'),
        int.parse(it[5] ?? '0'), int.parse(it[6] ?? '0'));
  }
  throw FormatException('Data non riconosciuta', testo);
}
