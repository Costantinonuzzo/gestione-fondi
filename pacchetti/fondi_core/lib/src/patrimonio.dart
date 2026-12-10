/// Patrimonio netto e andamento dei saldi nel tempo.
///
/// Il saldo di un conto in un giorno e' il saldo di partenza piu' i movimenti
/// registrati dalla data di partenza fino a quel giorno compreso (come nel
/// cruscotto). Prima della data di partenza il saldo del conto non e' noto:
/// nella serie del conto il punto manca, nel totale vale il saldo di partenza,
/// cosi' il patrimonio non fa salti quando si aggiunge un conto.
library;

/// Tipi di conto che rappresentano debiti: il loro saldo e' di solito negativo.
const tipiPassivita = {'carta_credito', 'prestito'};

/// Conti che non sono soldi da spendere: beni e investimenti (casa, auto,
/// fondi) e prestiti (debiti col meno, soldi prestati col piu'). Restano fuori
/// dal totale dei conti e dalla previsione, ma contano nel patrimonio.
const tipiNonLiquidi = {'investimenti', 'prestito'};

/// Conti di risparmio (conto deposito, salvadanai): soldi messi da parte,
/// liquidi ma non da spendere.
const tipiRisparmio = {'risparmio', 'salvadanaio'};

/// Conti di tutti i giorni: quelli che fanno il saldo disponibile.
bool contoSpendibile(String tipo) => !tipiNonLiquidi.contains(tipo) && !tipiRisparmio.contains(tipo);

enum GruppoPatrimonio {
  liquidita('Soldi sui conti'),
  investimenti('Investimenti e beni'),
  crediti('Soldi prestati'),
  debiti('Debiti');

  const GruppoPatrimonio(this.nome);
  final String nome;
}

/// Gruppo del patrimonio di un conto col suo saldo.
GruppoPatrimonio gruppoConto(String tipo, int saldoCent) => switch (tipo) {
      'investimenti' => GruppoPatrimonio.investimenti,
      'prestito' => saldoCent > 0 ? GruppoPatrimonio.crediti : GruppoPatrimonio.debiti,
      'carta_credito' when saldoCent < 0 => GruppoPatrimonio.debiti,
      _ => GruppoPatrimonio.liquidita,
    };

class ContoStorico {
  const ContoStorico({
    required this.id,
    required this.nome,
    required this.tipo,
    required this.condiviso,
    required this.saldoInizialeCent,
    required this.dataSaldoIniziale,
  });

  final String id;
  final String nome;
  final String tipo;

  /// Conto dello spazio di coppia.
  final bool condiviso;
  final int saldoInizialeCent;
  final DateTime dataSaldoIniziale;
}

/// Somma dei movimenti registrati di un conto in un giorno.
class MovimentoGiorno {
  const MovimentoGiorno(this.accountId, this.giorno, this.importoCent);
  final String accountId;
  final DateTime giorno;
  final int importoCent;
}

DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);

/// I giorni da [dal] ad [al] compresi.
List<DateTime> elencoGiorni(DateTime dal, DateTime al) {
  final fine = _giorno(al);
  return [for (var g = _giorno(dal); !g.isAfter(fine); g = DateTime(g.year, g.month, g.day + 1)) g];
}

/// Saldi giorno per giorno di ogni conto, dei due spazi e del totale.
class AndamentoSaldi {
  AndamentoSaldi._(this.giorni, this.conti, this.perConto, this.totale, this.condiviso, this.personale);

  factory AndamentoSaldi.calcola({
    required List<ContoStorico> conti,
    required List<MovimentoGiorno> movimenti,
    required DateTime dal,
    required DateTime al,
  }) {
    final giorni = elencoGiorni(dal, al);
    final perGiorno = <String, Map<DateTime, int>>{};
    for (final m in movimenti) {
      final g = _giorno(m.giorno);
      final mappa = perGiorno.putIfAbsent(m.accountId, () => {});
      mappa[g] = (mappa[g] ?? 0) + m.importoCent;
    }

    final perConto = <String, List<int?>>{};
    final totale = List<int>.filled(giorni.length, 0);
    final condiviso = List<int>.filled(giorni.length, 0);
    final personale = List<int>.filled(giorni.length, 0);
    for (final c in conti) {
      final partenza = _giorno(c.dataSaldoIniziale);
      final movimentiConto = perGiorno[c.id] ?? const <DateTime, int>{};
      // saldo alla fine del giorno prima del primo giorno mostrato
      var saldo = c.saldoInizialeCent;
      final primo = giorni.isEmpty ? null : giorni.first;
      if (primo != null) {
        for (final e in movimentiConto.entries) {
          if (!e.key.isBefore(partenza) && e.key.isBefore(primo)) saldo += e.value;
        }
      }
      final serie = <int?>[];
      for (var i = 0; i < giorni.length; i++) {
        final g = giorni[i];
        if (g.isBefore(partenza)) {
          serie.add(null);
        } else {
          saldo += movimentiConto[g] ?? 0;
          serie.add(saldo);
        }
        final valore = serie.last ?? c.saldoInizialeCent;
        totale[i] += valore;
        (c.condiviso ? condiviso : personale)[i] += valore;
      }
      perConto[c.id] = serie;
    }
    // il grafico parte dal primo giorno in cui almeno un conto e' noto
    final inizio = giorni.indexWhere((g) => conti.any((c) => !g.isBefore(_giorno(c.dataSaldoIniziale))));
    List<int?> daInizio(List<int> v) =>
        [for (var i = 0; i < v.length; i++) inizio < 0 || i < inizio ? null : v[i]];
    return AndamentoSaldi._(
        giorni, conti, perConto, daInizio(totale), daInizio(condiviso), daInizio(personale));
  }

  final List<DateTime> giorni;
  final List<ContoStorico> conti;

  /// Saldo di ogni conto per giorno; null prima della data di partenza.
  final Map<String, List<int?>> perConto;

  /// Patrimonio netto per giorno; null prima che ci sia un conto con una data di partenza.
  final List<int?> totale;

  /// Parte del totale nei conti di coppia e in quelli personali.
  final List<int?> condiviso;
  final List<int?> personale;

  int? get attuale => totale.lastOrNull;

  /// Primo valore noto del periodo, per la variazione.
  int? get iniziale => totale.where((v) => v != null).firstOrNull;

  int? get variazione => attuale == null || iniziale == null ? null : attuale! - iniziale!;

  /// Valore del totale a una data (o il primo noto dopo), per confronti come "un mese fa".
  int? totaleAl(DateTime data) {
    final g = _giorno(data);
    final i = giorni.indexWhere((x) => !x.isBefore(g));
    if (i < 0) return null;
    return totale.skip(i).where((v) => v != null).firstOrNull;
  }

  /// Variazione di un conto nel periodo: dal primo saldo noto all'ultimo.
  int? variazioneConto(String id) {
    final s = perConto[id]?.whereType<int>();
    if (s == null || s.isEmpty) return null;
    return s.last - s.first;
  }

  /// Saldo di oggi di un conto.
  int saldoAttuale(ContoStorico c) => perConto[c.id]?.lastOrNull ?? c.saldoInizialeCent;

  /// Totale di oggi per gruppo (solo i gruppi presenti), nell'ordine di [GruppoPatrimonio].
  Map<GruppoPatrimonio, int> perGruppo() {
    final out = <GruppoPatrimonio, int>{};
    for (final c in conti) {
      final v = saldoAttuale(c);
      out.update(gruppoConto(c.tipo, v), (t) => t + v, ifAbsent: () => v);
    }
    return {
      for (final g in GruppoPatrimonio.values)
        if (out[g] case final v?) g: v,
    };
  }

  /// Somma dei saldi positivi e negativi di oggi (attivita' e passivita').
  ({int attivita, int passivita}) composizione() {
    var attivita = 0, passivita = 0;
    for (final c in conti) {
      final v = perConto[c.id]?.lastOrNull ?? c.saldoInizialeCent;
      if (v < 0 || tipiPassivita.contains(c.tipo) && v <= 0) {
        passivita += v;
      } else {
        attivita += v;
      }
    }
    return (attivita: attivita, passivita: passivita);
  }
}

/// Patrimonio previsto nei prossimi mesi se si continua al ritmo recente.
class ProiezionePatrimonio {
  const ProiezionePatrimonio({
    required this.oggiCent,
    required this.alMeseCent,
    required this.punti,
    required this.giorniUsati,
  });

  final int oggiCent;

  /// Di quanto cresce (o cala) in media al mese.
  final int alMeseCent;

  /// Valori previsti tra 3, 6 e 12 mesi.
  final List<(DateTime, int)> punti;

  /// Giorni di storia usati per la stima.
  final int giorniUsati;

  int get tra12MesiCent => punti.last.$2;
}

/// Proiezione del patrimonio ([totale] giorno per giorno su [giorni]) con la
/// retta che segue meglio gli ultimi [giorniStorico] giorni: cosi' il giorno
/// dello stipendio o di una bolletta non sposta la stima. Null con meno di
/// [minimoGiorni] giorni noti.
ProiezionePatrimonio? proiettaPatrimonio({
  required List<DateTime> giorni,
  required List<int?> totale,
  required DateTime oggi,
  int giorniStorico = 180,
  int minimoGiorni = 60,
}) {
  final o = _giorno(oggi);
  final dal = DateTime(o.year, o.month, o.day - giorniStorico);
  final xs = <double>[];
  final ys = <double>[];
  int? ultimo;
  for (var i = 0; i < giorni.length && i < totale.length; i++) {
    final g = _giorno(giorni[i]);
    final v = totale[i];
    if (v == null || g.isBefore(dal) || g.isAfter(o)) continue;
    xs.add(DateTime.utc(g.year, g.month, g.day)
        .difference(DateTime.utc(o.year, o.month, o.day))
        .inDays
        .toDouble());
    ys.add(v.toDouble());
    ultimo = v;
  }
  if (xs.length < minimoGiorni || ultimo == null) return null;
  final n = xs.length;
  final mx = xs.reduce((a, b) => a + b) / n;
  final my = ys.reduce((a, b) => a + b) / n;
  var num = 0.0, den = 0.0;
  for (var i = 0; i < n; i++) {
    num += (xs[i] - mx) * (ys[i] - my);
    den += (xs[i] - mx) * (xs[i] - mx);
  }
  final pendenza = den == 0 ? 0.0 : num / den; // centesimi al giorno
  final oggiCent = ultimo;
  return ProiezionePatrimonio(
    oggiCent: oggiCent,
    alMeseCent: (pendenza * 30.44).round(),
    punti: [
      for (final m in const [3, 6, 12])
        if (DateTime(o.year, o.month + m, o.day) case final d)
          (
            d,
            oggiCent +
                (pendenza *
                        DateTime.utc(d.year, d.month, d.day)
                            .difference(DateTime.utc(o.year, o.month, o.day))
                            .inDays)
                    .round(),
          ),
    ],
    giorniUsati: n,
  );
}
