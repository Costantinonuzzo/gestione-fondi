/// Movimenti letti dal collegamento PSD2 con la banca (formato Enable Banking).
///
/// Diventano gli stessi movimenti proposti dell'estratto CSV, così passano per
/// lo stesso piano di import: regole, categorie, doppioni, scadenze.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'denaro.dart';
import 'piano_import.dart';
import 'revolut.dart';

String _nome(String nome) => nome.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();

final _salvadanaio = RegExp(r'\b(pocket|vault|salvadanaio)\b', caseSensitive: false);
final _rimborso = RegExp(r'\b(refund|rimborso|chargeback|storno)\b', caseSensitive: false);
final _carta = RegExp(r'\b(card|carta|pos)\b', caseSensitive: false);
final _prelievo = RegExp(r'\b(atm|bancomat|prelievo|prelevamento|cash withdrawal)\b', caseSensitive: false);

String? _testo(Object? v) {
  final s = v is String ? v.trim() : null;
  return s == null || s.isEmpty ? null : s;
}

/// Legge le transazioni restituite da `GET /accounts/{uid}/transactions`.
/// Solo quelle contabilizzate (BOOK); le altre arriveranno a una prossima lettura.
/// [contiPropri]: intestatari dei conti propri (es. il cointestato) per i giroconti.
EsitoImportRevolut leggiMovimentiBanca(
  List<Map<String, dynamic>> transazioni, {
  Iterable<String> contiPropri = const [],
}) {
  final propri = {for (final c in contiPropri) _nome(c): c};
  final movimenti = <MovimentoProposto>[];
  final scartate = <RigaScartata>[];
  final occorrenze = <String, int>{};

  for (var i = 0; i < transazioni.length; i++) {
    final t = transazioni[i];
    final numero = i + 1;
    final stato = (_testo(t['status']) ?? 'BOOK').toUpperCase();
    if (stato != 'BOOK') {
      scartate.add(RigaScartata(numero, MotivoScarto.nonCompletato, stato));
      continue;
    }
    final importo = t['transaction_amount'];
    final testoImporto = importo is Map ? '${importo['amount'] ?? ''}' : '';
    final int cent;
    try {
      cent = centesimiDaTesto(testoImporto).abs();
    } on FormatException catch (e) {
      scartate.add(RigaScartata(numero, MotivoScarto.rigaNonValida, e.message));
      continue;
    }
    if (cent == 0) {
      scartate.add(RigaScartata(numero, MotivoScarto.importoZero, testoImporto));
      continue;
    }
    final data = DateTime.tryParse(
      _testo(t['booking_date']) ?? _testo(t['value_date']) ?? _testo(t['transaction_date']) ?? '',
    );
    if (data == null) {
      scartate.add(RigaScartata(numero, MotivoScarto.rigaNonValida, 'data mancante'));
      continue;
    }
    // l'uscita si riconosce dall'indicatore o, in alcune banche, dal segno
    final uscita = (_testo(t['credit_debit_indicator']) ?? '').toUpperCase() == 'DBIT' ||
        testoImporto.trim().startsWith('-');
    final importoCent = uscita ? -cent : cent;
    final valuta = (importo is Map ? _testo(importo['currency']) : null)?.toUpperCase() ?? 'EUR';

    String? nomeDi(Object? parte) => parte is Map ? _testo(parte['name']) : null;
    final controparte = uscita ? nomeDi(t['creditor']) : nomeDi(t['debtor']);
    final informazioni = t['remittance_information'] is List
        ? _testo((t['remittance_information'] as List).whereType<String>().join(' '))
        : _testo(t['remittance_information']);
    final codice =
        t['bank_transaction_code'] is Map ? _testo(t['bank_transaction_code']['description']) : null;
    final descrizione = informazioni ?? controparte ?? codice ?? 'Movimento';
    final pagamentoCarta =
        _testo(t['merchant_category_code']) != null || (codice != null && _carta.hasMatch(codice));

    final saldoDopo = t['balance_after_transaction'];
    int? saldoCent;
    if (saldoDopo is Map && saldoDopo['amount'] != null) {
      try {
        saldoCent = centesimiDaTesto('${saldoDopo['amount']}');
      } on FormatException {
        saldoCent = null;
      }
    }

    final riga = RigaRevolut(
      numeroRiga: numero,
      tipoRevolut: uscita && _prelievo.hasMatch('$descrizione ${codice ?? ''}')
          ? 'ATM'
          : (pagamentoCarta ? 'CARD_PAYMENT' : 'TRANSFER'),
      prodotto: 'Current',
      dataInizio: data,
      dataCompletamento: data,
      descrizione: descrizione,
      importoCent: importoCent,
      commissioneCent: 0,
      valuta: valuta,
      stato: 'COMPLETED',
      saldoCent: saldoCent,
    );

    final collegato = controparte == null ? null : propri[_nome(controparte)];
    final salvadanaio =
        _salvadanaio.hasMatch(descrizione) || (controparte != null && _salvadanaio.hasMatch(controparte));
    final TipoMovimento tipo;
    if (collegato != null || salvadanaio) {
      tipo = TipoMovimento.giroconto;
    } else if (!uscita && _rimborso.hasMatch('$descrizione ${codice ?? ''}')) {
      tipo = TipoMovimento.rimborso;
    } else {
      tipo = uscita ? TipoMovimento.uscita : TipoMovimento.entrata;
    }

    // il riferimento della banca è stabile: rileggere lo stesso periodo non crea doppioni
    final riferimento = _testo(t['entry_reference']) ?? _testo(t['transaction_id']);
    final String hash;
    if (riferimento != null) {
      hash = 'eb:$riferimento';
    } else {
      final base = [data.toIso8601String(), descrizione, importoCent, valuta, controparte ?? ''].join('|');
      final volte = occorrenze.update(base, (v) => v + 1, ifAbsent: () => 1);
      hash = 'eb:${sha256.convert(utf8.encode('$base|$volte')).toString().substring(0, 32)}';
    }

    movimenti.add(
      MovimentoProposto(
        riga: riga,
        tipo: tipo,
        data: data,
        importoCent: importoCent,
        valuta: valuta,
        descrizione: descrizione,
        importHash: hash,
        versoSalvadanaio: salvadanaio,
        controparte: controparte ?? estraiControparte(riga),
        contoProprioCollegato: collegato,
        probabileContoCointestato: controparte != null && controparte.contains(' & '),
      ),
    );
  }
  return EsitoImportRevolut(movimenti, scartate, transazioni.length);
}

/// Movimento non ancora contabilizzato (stato PDNG): la banca lo mostra ma
/// puo' ancora cambiare importo o sparire, quindi non entra nei movimenti.
class MovimentoInAttesa {
  const MovimentoInAttesa({
    required this.data,
    required this.importoCent,
    required this.descrizione,
    this.valuta = 'EUR',
  });

  final DateTime data;

  /// Negativo per le uscite.
  final int importoCent;
  final String descrizione;
  final String valuta;
}

/// I movimenti in attesa (PDNG) della risposta della banca, dal piu' recente.
List<MovimentoInAttesa> leggiInAttesa(List<Map<String, dynamic>> transazioni) {
  final out = <MovimentoInAttesa>[];
  for (final t in transazioni) {
    if ((_testo(t['status']) ?? 'BOOK').toUpperCase() != 'PDNG') continue;
    final importo = t['transaction_amount'];
    final testoImporto = importo is Map ? '${importo['amount'] ?? ''}' : '';
    final int cent;
    try {
      cent = centesimiDaTesto(testoImporto).abs();
    } on FormatException {
      continue;
    }
    if (cent == 0) continue;
    final data = DateTime.tryParse(
      _testo(t['transaction_date']) ?? _testo(t['value_date']) ?? _testo(t['booking_date']) ?? '',
    );
    if (data == null) continue;
    final uscita = (_testo(t['credit_debit_indicator']) ?? '').toUpperCase() == 'DBIT' ||
        testoImporto.trim().startsWith('-');
    String? nomeDi(Object? parte) => parte is Map ? _testo(parte['name']) : null;
    final controparte = uscita ? nomeDi(t['creditor']) : nomeDi(t['debtor']);
    final informazioni = t['remittance_information'] is List
        ? _testo((t['remittance_information'] as List).whereType<String>().join(' '))
        : _testo(t['remittance_information']);
    out.add(
      MovimentoInAttesa(
        data: data,
        importoCent: uscita ? -cent : cent,
        descrizione: informazioni ?? controparte ?? 'Movimento in attesa',
        valuta: (importo is Map ? _testo(importo['currency']) : null)?.toUpperCase() ?? 'EUR',
      ),
    );
  }
  out.sort((a, b) => b.data.compareTo(a.data));
  return out;
}

/// Tipi di saldo (ISO 20022) che comprendono anche i movimenti non ancora
/// contabilizzati: disponibile (ITAV, CLAV, FWAV) e atteso (XPCD, INTM).
const tipiSaldoConAttesa = {'ITAV', 'CLAV', 'FWAV', 'XPCD', 'INTM'};

/// Il saldo scelto nella risposta della banca, con il suo tipo.
class SaldoLetto {
  const SaldoLetto(this.cent, this.tipo);
  final int cent;

  /// `balance_type` della banca (null se non lo dice).
  final String? tipo;

  /// Il saldo ha gia' tolto (o aggiunto) i movimenti in attesa.
  bool get comprendeInAttesa => tipiSaldoConAttesa.contains(tipo);
}

/// Saldo dalla risposta di `GET /accounts/{uid}/balances`, preferendo il contabile.
SaldoLetto? saldoBancaLetto(List<Map<String, dynamic>> saldi) {
  const preferiti = ['CLBD', 'ITBD', 'XPCD', 'ITAV', 'CLAV', 'FWAV', 'OPBD'];
  Map<String, dynamic>? scelto;
  for (final tipo in preferiti) {
    scelto = saldi.where((s) => s['balance_type'] == tipo).firstOrNull;
    if (scelto != null) break;
  }
  scelto ??= saldi.firstOrNull;
  final importo = scelto?['balance_amount'];
  if (importo is! Map) return null;
  try {
    return SaldoLetto(centesimiDaTesto('${importo['amount']}'), _testo(scelto?['balance_type']));
  } on FormatException {
    return null;
  }
}

/// Il solo importo di [saldoBancaLetto].
int? saldoBanca(List<Map<String, dynamic>> saldi) => saldoBancaLetto(saldi)?.cent;

/// Il saldo della banca da confrontare con i movimenti contabilizzati dell'app.
///
/// Revolut, per esempio, da' solo il saldo disponibile (ITAV), da cui ha gia'
/// tolto i pagamenti con carta ancora in attesa: se l'app si allineasse a quel
/// saldo, alla contabilizzazione li toglierebbe una seconda volta. Quando il
/// saldo comprende le voci in attesa, qui si rimettono (le uscite in attesa
/// sono negative, quindi si sottraggono).
int? saldoContabileBanca(List<Map<String, dynamic>> saldi, List<MovimentoInAttesa> inAttesa) {
  final s = saldoBancaLetto(saldi);
  if (s == null) return null;
  if (!s.comprendeInAttesa) return s.cent;
  return s.cent - inAttesa.fold<int>(0, (t, m) => t + m.importoCent);
}

/// Da che giorno chiedere i movimenti alla banca.
/// - dopo un aggiornamento: dieci giorni prima, per i pagamenti con carta contabilizzati in ritardo
///   (i doppioni si riconoscono dal riferimento della banca);
/// - la prima volta, su un conto con movimenti già importati (es. dal CSV): dal giorno
///   dopo l'ultimo, per non creare doppioni;
/// - altrimenti gli ultimi 89 giorni (il PSD2 garantisce 90 giorni di storico).
DateTime dataInizioLettura(
    {required DateTime oggi, DateTime? ultimoAggiornamento, DateTime? ultimoMovimento}) {
  final giorno = DateTime(oggi.year, oggi.month, oggi.day);
  final minimo = DateTime(giorno.year, giorno.month, giorno.day - 89);
  DateTime limita(DateTime d) => d.isBefore(minimo) ? minimo : (d.isAfter(giorno) ? giorno : d);
  if (ultimoAggiornamento != null) {
    return limita(
        DateTime(ultimoAggiornamento.year, ultimoAggiornamento.month, ultimoAggiornamento.day - 10));
  }
  if (ultimoMovimento != null) {
    return limita(DateTime(ultimoMovimento.year, ultimoMovimento.month, ultimoMovimento.day + 1));
  }
  return minimo;
}

/// Saldo di partenza di un conto ancora vuoto collegato alla banca, cosi' che
/// saldo di partenza + movimenti letti = saldo della banca. Usa il saldo dopo il
/// primo movimento se la banca lo indica, altrimenti il saldo attuale meno i movimenti.
SaldoPartenza saldoPartenzaBanca(EsitoImportRevolut esito, int saldoAttualeCent, {required DateTime oggi}) {
  final daMovimenti = saldoPartenza(esito, ProdottoRevolut.corrente);
  if (daMovimenti != null) return daMovimenti;
  if (esito.movimenti.isEmpty) {
    return SaldoPartenza(DateTime(oggi.year, oggi.month, oggi.day), saldoAttualeCent);
  }
  final somma = esito.movimenti.fold<int>(0, (s, m) => s + m.importoCent);
  final primo = esito.movimenti.map((m) => m.data).reduce((a, b) => a.isBefore(b) ? a : b);
  return SaldoPartenza(DateTime(primo.year, primo.month, primo.day), saldoAttualeCent - somma);
}

/// Movimento ridotto a quello che serve per riconoscerlo tra due fonti.
typedef MovimentoDaAbbinare = ({DateTime data, int importoCent});

/// Abbina i movimenti letti dalla banca ([nuovi]) a quelli dell'estratto conto
/// ([vecchi]) che descrivono lo stesso pagamento: stesso importo e date a non
/// piu' di [giorni] giorni (la banca e l'estratto possono usare la data di
/// contabilizzazione o quella dell'operazione). Ogni movimento si abbina al
/// piu' una volta, preferendo le date piu' vicine.
/// Restituisce, per indice di [nuovi], l'indice del movimento di [vecchi].
Map<int, int> abbinaMovimenti(
  List<MovimentoDaAbbinare> vecchi,
  List<MovimentoDaAbbinare> nuovi, {
  int giorni = 3,
}) {
  int giorno(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;
  final coppie = <({int nuovo, int vecchio, int distanza})>[];
  for (var n = 0; n < nuovi.length; n++) {
    for (var v = 0; v < vecchi.length; v++) {
      if (nuovi[n].importoCent != vecchi[v].importoCent) continue;
      final distanza = (giorno(nuovi[n].data) - giorno(vecchi[v].data)).abs();
      if (distanza <= giorni) coppie.add((nuovo: n, vecchio: v, distanza: distanza));
    }
  }
  coppie.sort((a, b) {
    final d = a.distanza.compareTo(b.distanza);
    if (d != 0) return d;
    final n = a.nuovo.compareTo(b.nuovo);
    return n != 0 ? n : a.vecchio.compareTo(b.vecchio);
  });
  final abbinati = <int, int>{};
  final usati = <int>{};
  for (final c in coppie) {
    if (abbinati.containsKey(c.nuovo) || usati.contains(c.vecchio)) continue;
    abbinati[c.nuovo] = c.vecchio;
    usati.add(c.vecchio);
  }
  return abbinati;
}
