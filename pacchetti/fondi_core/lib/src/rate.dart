/// Acquisti a rate (Klarna, Scalapay, PayPal in 3 rate, Revolut Pay later...):
/// li riconosce nei movimenti, propone il piano e conta quanto resta da pagare.
library;

import 'dart:math' as math;

import 'giorni.dart';
import 'regole.dart';
import 'ricorrenze.dart';
import 'rilevamento.dart' show MovimentoStorico;

/// Un servizio "compra ora, paga dopo" e il piano che propone di solito.
class FornitoreRate {
  const FornitoreRate(
    this.nome,
    this.parole, {
    this.rateAbituali = 3,
    this.frequenza = Frequenza.mensile,
    this.soloSeDiceRate = false,
  });

  final String nome;

  /// Parole (gia' normalizzate) che lo riconoscono nella descrizione.
  final List<String> parole;

  /// Quante rate fa di solito (in Italia quasi sempre 3).
  final int rateAbituali;
  final Frequenza frequenza;

  /// Il nome da solo non basta (PayPal fa anche pagamenti normali): la
  /// descrizione deve parlare di rate.
  final bool soloSeDiceRate;
}

const fornitoriRate = <FornitoreRate>[
  FornitoreRate('Klarna', ['klarna']),
  FornitoreRate('Scalapay', ['scalapay']),
  FornitoreRate('PayPal', ['paypal'], soloSeDiceRate: true),
  FornitoreRate('Revolut Pay later', ['pay later', 'paga dopo', 'paga in 3', 'pagamento rateale']),
  FornitoreRate(
    'Clearpay',
    ['clearpay', 'afterpay'],
    rateAbituali: 4,
    frequenza: Frequenza(UnitaFrequenza.settimana, intervallo: 2),
  ),
  FornitoreRate('PagoDIL', ['pagodil']),
  FornitoreRate('HeidiPay', ['heidipay']),
  FornitoreRate('Soisy', ['soisy']),
  // "alma" e' anche un nome e una parola comune (Bar Alma): serve che parli di rate
  FornitoreRate('Alma', ['alma'], soloSeDiceRate: true),
];

const _paroleRate = [
  'rate',
  'rata',
  'rateale',
  'installment',
  'installments',
  'pay in 3',
  'paga in 3',
  'in 3 rate',
  'in 4 rate',
];

List<String> _parole(String testo) => [
      for (final p in normalizzaTesto(testo).split(RegExp(r'[^a-z0-9]+')))
        if (p.isNotEmpty) p,
    ];

DateTime _g(DateTime d) => DateTime(d.year, d.month, d.day);

/// Il servizio a rate nominato nella descrizione di un movimento, o null.
FornitoreRate? fornitoreRate(String descrizione) {
  final parole = _parole(descrizione);
  if (parole.isEmpty) return null;
  final frase = ' ${parole.join(' ')} ';
  for (final f in fornitoriRate) {
    if (!f.parole.any((p) => frase.contains(' $p '))) continue;
    if (f.soloSeDiceRate && !_paroleRate.any((p) => frase.contains(' $p '))) continue;
    return f;
  }
  return null;
}

/// La frequenza delle rate ancorata al giorno della prima.
Frequenza frequenzaRate(Frequenza f, DateTime inizio) => f.unita == UnitaFrequenza.settimana
    ? f
    : Frequenza(f.unita, intervallo: f.intervallo, giorno: inizio.day);

/// Data della rata numero [n] (1 = la prima, il giorno di [inizio]).
DateTime dataRata(Frequenza f, DateTime inizio, int n) => occorrenze(
      f,
      inizio,
      dal: inizio,
      al: DateTime(inizio.year + 10, inizio.month, inizio.day),
    ).elementAt(n - 1);

/// Un acquisto a rate riconosciuto nei movimenti, da salvare come scadenza.
class PianoRateProposto {
  PianoRateProposto({
    required this.fornitore,
    required this.nome,
    required this.testo,
    required this.rataCent,
    required this.pagamenti,
    required this.totaleRate,
    required this.accountId,
    required this.spaceId,
    this.categoryId,
  }) : assert(pagamenti.isNotEmpty);

  final FornitoreRate fornitore;

  /// Descrizione dell'ultimo pagamento (es. "Klarna").
  final String nome;

  /// Testo normalizzato con cui riconoscere le prossime rate.
  final String testo;

  /// Importo di una rata, positivo.
  final int rataCent;

  /// Rate gia' pagate: data e id del movimento, dalla piu' vecchia.
  final List<(DateTime, String)> pagamenti;

  /// Rate in tutto (proposta: si puo' correggere).
  final int totaleRate;
  final String accountId;
  final String spaceId;
  final String? categoryId;

  DateTime get inizio => _g(pagamenti.first.$1);
  Frequenza get frequenza => frequenzaRate(fornitore.frequenza, inizio);
  int get pagate => pagamenti.length;
  int get rimanenti => math.max(0, totaleRate - pagate);
  int get residuoCent => rimanenti * rataCent;
  int get totaleCent => totaleRate * rataCent;

  /// Giorno dell'ultima rata.
  DateTime get fine => dataRata(frequenza, inizio, totaleRate);

  /// Prossima rata da pagare, null se non ne restano.
  DateTime? get prossima => rimanenti == 0 ? null : dataRata(frequenza, inizio, pagate + 1);
  List<String> get movimenti => [for (final p in pagamenti) p.$2];

  /// Lo stesso piano con un altro numero di rate.
  PianoRateProposto conRate(int totale) => PianoRateProposto(
        fornitore: fornitore,
        nome: nome,
        testo: testo,
        rataCent: rataCent,
        pagamenti: pagamenti,
        totaleRate: totale,
        accountId: accountId,
        spaceId: spaceId,
        categoryId: categoryId,
      );
}

/// Trova nei movimenti gli acquisti a rate ancora in corso: almeno due rate
/// uguali dello stesso servizio sullo stesso conto, a distanza regolare, con
/// l'ultima recente e meno rate pagate di quante ne fa di solito il servizio.
/// Un pagamento solo non basta: Klarna e PayPal fanno anche pagamenti normali.
List<PianoRateProposto> rilevaRate(Iterable<MovimentoStorico> movimenti, {required DateTime oggi}) {
  final gruppi = <String, List<(MovimentoStorico, FornitoreRate)>>{};
  for (final m in movimenti) {
    if (m.recurrenceId != null || m.tipo != 'uscita' || m.importoCent >= 0) continue;
    final f = fornitoreRate(m.descrizione);
    if (f == null) continue;
    (gruppi['${m.spaceId}|${m.accountId}|${f.nome}|${m.importoCent}'] ??= []).add((m, f));
  }
  final o = _g(oggi);
  final proposte = <PianoRateProposto>[];
  for (final gruppo in gruppi.values) {
    gruppo.sort((a, b) => a.$1.data.compareTo(b.$1.data));
    final f = gruppo.first.$2;
    final periodo = f.frequenza.giorniPeriodo;
    // mensile: da 23 a 37 giorni; ogni due settimane: da 11 a 17
    final minimo = periodo - periodo ~/ 5 - 1, massimo = periodo + periodo ~/ 5 + 1;
    var serie = <MovimentoStorico>[];
    void chiudi() {
      if (serie.length >= 2 &&
          serie.length < f.rateAbituali &&
          giorniTra(serie.last.data, o) <= periodo * 1.5 + 5) {
        final ultimo = serie.last;
        proposte.add(
          PianoRateProposto(
            fornitore: f,
            nome: ultimo.descrizione,
            testo: normalizzaTesto(ultimo.descrizione),
            rataCent: -ultimo.importoCent,
            pagamenti: [for (final m in serie) (_g(m.data), m.id)],
            totaleRate: f.rateAbituali,
            accountId: ultimo.accountId,
            spaceId: ultimo.spaceId,
            categoryId: serie.reversed.map((m) => m.categoryId).whereType<String>().firstOrNull,
          ),
        );
      }
      serie = [];
    }

    for (final (m, _) in gruppo) {
      if (serie.isNotEmpty) {
        final distanza = giorniTra(serie.last.data, m.data);
        if (distanza == 0) continue; // doppione dello stesso giorno
        if (distanza < minimo || distanza > massimo) chiudi();
      }
      serie.add(m);
    }
    chiudi();
  }
  proposte.sort((a, b) => b.residuoCent.compareTo(a.residuoCent));
  return proposte;
}

/// Un acquisto a rate salvato come scadenza con una data di fine.
class PianoRate {
  PianoRate({
    required this.id,
    required this.nome,
    required this.rataCent,
    required this.frequenza,
    required this.inizio,
    required this.fine,
    required DateTime oggi,
    this.pagamenti = const [],
  }) : _oggi = _g(oggi);

  final String id;
  final String nome;

  /// Importo di una rata, positivo.
  final int rataCent;
  final Frequenza frequenza;
  final DateTime inizio;
  final DateTime fine;

  /// Date delle rate pagate (collegate alla scadenza).
  final List<DateTime> pagamenti;
  final DateTime _oggi;

  /// I giorni di tutte le rate, dalla prima all'ultima.
  late final List<DateTime> date = occorrenze(frequenza, inizio, dal: inizio, al: fine, fine: fine).toList();

  int get totali => date.length;

  /// Rate collegate o gia' passate (una rata scaduta si considera pagata).
  int get pagate => math.min(totali, math.max(pagamenti.length, date.where((d) => !d.isAfter(_oggi)).length));
  int get rimanenti => totali - pagate;
  int get residuoCent => rimanenti * rataCent;
  int get totaleCent => totali * rataCent;
  bool get finito => rimanenti == 0;

  /// Prossima rata dopo oggi, null se finito.
  DateTime? get prossima => date.where((d) => d.isAfter(_oggi)).firstOrNull;
}

/// Il quadro degli acquisti a rate ancora aperti.
class RateInCorso {
  const RateInCorso(this.piani);

  /// Piani non finiti, dal piu' vicino alla fine.
  final List<PianoRate> piani;

  int get residuoCent => piani.fold(0, (t, p) => t + p.residuoCent);
  int get rateRimanenti => piani.fold(0, (t, p) => t + p.rimanenti);

  /// Quanto pesano al mese finche' durano.
  int get alMeseCent => piani.fold(0, (t, p) => t + mensileEquivalenteCent(p.rataCent, p.frequenza));

  /// Giorno dell'ultima rata dell'ultimo piano.
  DateTime? get ultimaRata =>
      piani.isEmpty ? null : piani.map((p) => p.fine).reduce((a, b) => a.isAfter(b) ? a : b);
}

RateInCorso rateInCorso(Iterable<PianoRate> piani) => RateInCorso([
      for (final p in piani)
        if (!p.finito) p
    ]..sort((a, b) => a.fine.compareTo(b.fine)));
