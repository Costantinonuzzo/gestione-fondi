/// Scadenze ricorrenti (abbonamenti, bollette, affitto, bollo...): frequenza
/// in formato RRULE (sottoinsieme di RFC 5545), date successive, stato del
/// pagamento e costo mensile equivalente.
library;

enum UnitaFrequenza { settimana, mese, anno }

/// Una frequenza come "ogni 2 mesi il giorno 5" o "ogni anno il 31 gennaio".
class Frequenza {
  const Frequenza(this.unita, {this.intervallo = 1, this.giorno, this.mese});

  final UnitaFrequenza unita;
  final int intervallo;

  /// Giorno del mese (1-31, -1 = ultimo giorno). Null = quello della data di inizio.
  final int? giorno;

  /// Mese (1-12) per le frequenze annuali. Null = quello della data di inizio.
  final int? mese;

  static const settimanale = Frequenza(UnitaFrequenza.settimana);
  static const mensile = Frequenza(UnitaFrequenza.mese);
  static const bimestrale = Frequenza(UnitaFrequenza.mese, intervallo: 2);
  static const trimestrale = Frequenza(UnitaFrequenza.mese, intervallo: 3);
  static const semestrale = Frequenza(UnitaFrequenza.mese, intervallo: 6);
  static const annuale = Frequenza(UnitaFrequenza.anno);
  static const biennale = Frequenza(UnitaFrequenza.anno, intervallo: 2);

  /// Quante volte all'anno, in media.
  double get voltePerAnno => switch (unita) {
        UnitaFrequenza.settimana => 52.1775 / intervallo,
        UnitaFrequenza.mese => 12 / intervallo,
        UnitaFrequenza.anno => 1 / intervallo,
      };

  /// Durata approssimativa di un periodo, in giorni.
  int get giorniPeriodo => (365.25 / voltePerAnno).round();

  String toRrule() {
    final parti = [
      'FREQ=${switch (unita) {
        UnitaFrequenza.settimana => 'WEEKLY',
        UnitaFrequenza.mese => 'MONTHLY',
        UnitaFrequenza.anno => 'YEARLY',
      }}',
      if (intervallo != 1) 'INTERVAL=$intervallo',
      if (mese != null && unita == UnitaFrequenza.anno) 'BYMONTH=$mese',
      if (giorno != null && unita != UnitaFrequenza.settimana) 'BYMONTHDAY=$giorno',
    ];
    return parti.join(';');
  }

  /// Legge una RRULE; lancia [FormatException] se usa parti non supportate.
  static Frequenza daRrule(String rrule) {
    final campi = <String, String>{};
    for (final p in rrule.replaceFirst(RegExp('^RRULE:', caseSensitive: false), '').split(';')) {
      if (p.trim().isEmpty) continue;
      final i = p.indexOf('=');
      if (i < 0) throw FormatException('RRULE non valida', rrule);
      campi[p.substring(0, i).trim().toUpperCase()] = p.substring(i + 1).trim().toUpperCase();
    }
    final unita = switch (campi['FREQ']) {
      'WEEKLY' => UnitaFrequenza.settimana,
      'MONTHLY' => UnitaFrequenza.mese,
      'YEARLY' => UnitaFrequenza.anno,
      _ => throw FormatException('Frequenza non supportata', rrule),
    };
    int? intero(String chiave) {
      final v = campi[chiave];
      if (v == null) return null;
      return int.tryParse(v) ?? (throw FormatException('$chiave non valido', rrule));
    }

    final intervallo = intero('INTERVAL') ?? 1;
    if (intervallo < 1) throw FormatException('INTERVAL non valido', rrule);
    return Frequenza(unita, intervallo: intervallo, giorno: intero('BYMONTHDAY'), mese: intero('BYMONTH'));
  }

  @override
  bool operator ==(Object other) =>
      other is Frequenza &&
      other.unita == unita &&
      other.intervallo == intervallo &&
      other.giorno == giorno &&
      other.mese == mese;

  @override
  int get hashCode => Object.hash(unita, intervallo, giorno, mese);
}

const _mesi = [
  'gennaio',
  'febbraio',
  'marzo',
  'aprile',
  'maggio',
  'giugno',
  'luglio',
  'agosto',
  'settembre',
  'ottobre',
  'novembre',
  'dicembre',
];

/// Nome italiano del mese (1 = gennaio).
String nomeMese(int mese) => _mesi[mese - 1];

/// Descrizione in italiano, es. "Ogni mese, il giorno 5".
String descriviFrequenza(Frequenza f, DateTime inizio) {
  final giorno = f.giorno ?? inizio.day;
  final quando = giorno == -1 ? 'l\'ultimo giorno' : 'il giorno $giorno';
  switch (f.unita) {
    case UnitaFrequenza.settimana:
      return f.intervallo == 1 ? 'Ogni settimana' : 'Ogni ${f.intervallo} settimane';
    case UnitaFrequenza.mese:
      final ogni = switch (f.intervallo) {
        1 => 'Ogni mese',
        2 => 'Ogni 2 mesi',
        3 => 'Ogni 3 mesi',
        6 => 'Ogni 6 mesi',
        final n => 'Ogni $n mesi',
      };
      return '$ogni, $quando';
    case UnitaFrequenza.anno:
      final mese = _mesi[(f.mese ?? inizio.month) - 1];
      final g = giorno == -1 ? 'a fine $mese' : 'il $giorno $mese';
      return f.intervallo == 1 ? 'Ogni anno, $g' : 'Ogni ${f.intervallo} anni, $g';
  }
}

DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);

int _giorniNelMese(int anno, int mese) => DateTime(anno, mese + 1, 0).day;

DateTime _nelMese(int anno, int mese, int giorno) {
  final ultimo = _giorniNelMese(anno, mese);
  final g = giorno == -1 || giorno > ultimo ? ultimo : giorno;
  return DateTime(anno, mese, g);
}

/// Date della ricorrenza tra [dal] e [al] inclusi, a partire da [inizio].
/// I giorni che non esistono (31 in un mese da 30) cadono sull'ultimo del mese.
Iterable<DateTime> occorrenze(
  Frequenza f,
  DateTime inizio, {
  required DateTime dal,
  required DateTime al,
  DateTime? fine,
}) sync* {
  final primo = _giorno(inizio);
  final limite = fine != null && _giorno(fine).isBefore(_giorno(al)) ? _giorno(fine) : _giorno(al);
  final da = _giorno(dal);
  for (var n = 0; n < 100000; n++) {
    final DateTime d;
    switch (f.unita) {
      case UnitaFrequenza.settimana:
        d = DateTime(primo.year, primo.month, primo.day + 7 * f.intervallo * n);
      case UnitaFrequenza.mese:
        final mesi = primo.month - 1 + f.intervallo * n;
        d = _nelMese(primo.year + mesi ~/ 12, mesi % 12 + 1, f.giorno ?? primo.day);
      case UnitaFrequenza.anno:
        d = _nelMese(primo.year + f.intervallo * n, f.mese ?? primo.month, f.giorno ?? primo.day);
    }
    if (d.isAfter(limite)) return;
    if (d.isBefore(primo) || d.isBefore(da)) continue;
    yield d;
  }
}

/// Prima data della ricorrenza uguale o successiva a [da], o null se e' finita.
DateTime? prossimaData(Frequenza f, DateTime inizio, DateTime da, {DateTime? fine}) {
  final e =
      occorrenze(f, inizio, dal: da, al: DateTime(da.year + f.intervallo + 2, da.month, da.day), fine: fine);
  return e.isEmpty ? null : e.first;
}

/// Spesa (o entrata) prevista una volta sola: finisce il giorno in cui inizia.
bool eUnaTantum(DateTime inizio, DateTime? fine) => fine != null && !_giorno(fine).isAfter(_giorno(inizio));

/// Costo equivalente al mese (es. bollo annuale / 12), con segno.
int mensileEquivalenteCent(int importoCent, Frequenza f) => (importoCent * f.voltePerAnno / 12).round();

enum StatoPagamento {
  /// La prossima scadenza e' nel futuro e la precedente risulta pagata (o non c'era).
  inRegola,

  /// La scadenza e' passata da poco e il pagamento non e' ancora tra i movimenti.
  daVerificare,
}

class StatoScadenza {
  const StatoScadenza(
      {required this.prossima, required this.stato, this.ultimoPagamento, this.scadenzaAperta});

  /// Prossima data da pagare (null se la ricorrenza e' terminata).
  final DateTime? prossima;
  final StatoPagamento stato;
  final DateTime? ultimoPagamento;

  /// Scadenza passata senza pagamento trovato (solo se [stato] e' daVerificare).
  final DateTime? scadenzaAperta;
}

/// Stato di una scadenza dati i pagamenti collegati.
/// Un pagamento copre la scadenza se cade entro [tolleranza] giorni da essa
/// (di default un terzo del periodo, massimo 10 giorni).
StatoScadenza statoScadenza({
  required Frequenza frequenza,
  required DateTime inizio,
  DateTime? fine,
  required Iterable<DateTime> pagamenti,
  required DateTime oggi,
  int? tolleranza,
}) {
  final oggiG = _giorno(oggi);
  final toll = tolleranza ?? (frequenza.giorniPeriodo ~/ 3).clamp(1, 10);
  final pagati = [for (final p in pagamenti) _giorno(p)]..sort();
  bool coperta(DateTime s) => pagati.any((p) => p.difference(s).inDays.abs() <= toll);

  // l'ultima scadenza passata conta solo se e' recente: quelle vecchie senza
  // pagamenti registrati sono precedenti all'uso dell'app
  final passate = occorrenze(frequenza, inizio,
          dal: oggiG.subtract(Duration(days: frequenza.giorniPeriodo)), al: oggiG, fine: fine)
      .toList();
  final ultima = passate.isEmpty ? null : passate.last;
  var prossima = prossimaData(frequenza, inizio, oggiG.add(const Duration(days: 1)), fine: fine);
  // pagata in anticipo: si passa a quella dopo
  if (prossima != null && coperta(prossima)) {
    prossima = prossimaData(frequenza, inizio, prossima.add(const Duration(days: 1)), fine: fine);
  }
  // una spesa prevista una volta sola, passata da due settimane, e' chiusa anche
  // senza un pagamento collegato (spesso non c'e' un testo per riconoscerlo)
  final finestra = eUnaTantum(inizio, fine) ? 14 : frequenza.giorniPeriodo ~/ 2;
  final aperta = ultima != null && !coperta(ultima) && oggiG.difference(ultima).inDays <= finestra;
  return StatoScadenza(
    prossima: aperta ? ultima : prossima,
    stato: aperta ? StatoPagamento.daVerificare : StatoPagamento.inRegola,
    ultimoPagamento: pagati.isEmpty ? null : pagati.last,
    scadenzaAperta: aperta ? ultima : null,
  );
}
