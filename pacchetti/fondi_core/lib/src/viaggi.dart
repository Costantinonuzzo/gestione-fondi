/// Viaggi ed eventi (vacanza, matrimonio, trasloco): periodo, budget, valuta
/// del posto e riepilogo delle spese, che sono i movimenti con l'etichetta del
/// viaggio.
library;

import 'avvisi.dart';
import 'denaro.dart';

/// Valute piu' comuni per i viaggi: codice ISO e nome.
const valuteViaggio = <String, String>{
  'USD': 'Dollaro statunitense',
  'GBP': 'Sterlina britannica',
  'CHF': 'Franco svizzero',
  'JPY': 'Yen giapponese',
  'CAD': 'Dollaro canadese',
  'AUD': 'Dollaro australiano',
  'CZK': 'Corona ceca',
  'DKK': 'Corona danese',
  'SEK': 'Corona svedese',
  'NOK': 'Corona norvegese',
  'PLN': 'Zloty polacco',
  'HUF': 'Fiorino ungherese',
  'RON': 'Leu rumeno',
  'TRY': 'Lira turca',
  'MAD': 'Dirham marocchino',
  'EGP': 'Sterlina egiziana',
  'AED': 'Dirham degli Emirati',
  'THB': 'Baht thailandese',
  'CNY': 'Yuan cinese',
  'MXN': 'Peso messicano',
  'BRL': 'Real brasiliano',
  'ISK': 'Corona islandese',
  'ALL': 'Lek albanese',
};

/// Valute senza decimali (gli importi si scrivono senza centesimi).
const _senzaDecimali = {'JPY', 'HUF', 'ISK'};

DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);

enum StatoViaggio { futuro, inCorso, finito }

class Viaggio {
  const Viaggio({
    required this.id,
    required this.spaceId,
    required this.nome,
    required this.dal,
    required this.al,
    this.budgetCent,
    this.valuta,
    this.cambio,
    this.tagId,
    this.note,
  });

  final String id;
  final String spaceId;
  final String nome;
  final DateTime dal;
  final DateTime al;
  final int? budgetCent;

  /// Valuta del posto (null = euro).
  final String? valuta;

  /// Unita' di [valuta] per 1 euro (es. 1,08 dollari).
  final double? cambio;
  final String? tagId;
  final String? note;

  int get giorni => _giorno(al).difference(_giorno(dal)).inDays + 1;

  bool get conValuta => valuta != null && valuta != 'EUR' && cambio != null && cambio! > 0;

  StatoViaggio stato(DateTime oggi) {
    final o = _giorno(oggi);
    if (o.isBefore(_giorno(dal))) return StatoViaggio.futuro;
    if (o.isAfter(_giorno(al))) return StatoViaggio.finito;
    return StatoViaggio.inCorso;
  }

  /// Centesimi di euro per [centValuta] centesimi della valuta del viaggio.
  int inEuro(int centValuta) => conValuta ? (centValuta / cambio!).round() : centValuta;

  /// Centesimi della valuta del viaggio per [centEuro].
  int inValuta(int centEuro) => conValuta ? (centEuro * cambio!).round() : centEuro;
}

/// Importo in una valuta qualsiasi: "45,00 USD", "1.200 JPY".
String formattaValuta(int cent, String valuta) {
  if (valuta == 'EUR') return formattaEuro(cent);
  if (_senzaDecimali.contains(valuta)) {
    return formattaEuro((cent / 100).round() * 100, simbolo: valuta).replaceFirst(',00 ', ' ');
  }
  return formattaEuro(cent, simbolo: valuta);
}

/// Una spesa del viaggio (un movimento con la sua etichetta).
class SpesaViaggio {
  const SpesaViaggio({
    required this.transactionId,
    required this.data,
    required this.importoCent,
    required this.descrizione,
    this.categoria,
    this.conto,
  });

  final String transactionId;
  final DateTime data;

  /// Positivo per le spese, negativo per i rimborsi.
  final int importoCent;
  final String descrizione;

  /// Macro-categoria (null = senza categoria).
  final String? categoria;
  final String? conto;
}

class RiepilogoViaggio {
  RiepilogoViaggio(this.viaggio, List<SpesaViaggio> spese, {required DateTime oggi})
      : spese = [...spese]..sort((a, b) => b.data.compareTo(a.data)),
        oggi = _giorno(oggi);

  final Viaggio viaggio;

  /// Dalla piu' recente.
  final List<SpesaViaggio> spese;
  final DateTime oggi;

  int get totaleCent => spese.fold(0, (t, s) => t + s.importoCent);

  /// Per macro-categoria, dalla piu' pesante.
  List<(String, int)> get perCategoria {
    final m = <String, int>{};
    for (final s in spese) {
      final c = s.categoria ?? 'Senza categoria';
      m.update(c, (v) => v + s.importoCent, ifAbsent: () => s.importoCent);
    }
    return [
      for (final e in m.entries)
        if (e.value > 0) (e.key, e.value),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// Giorni del viaggio passati (tutti se e' finito, 0 se non e' iniziato).
  int get giorniPassati => switch (viaggio.stato(oggi)) {
        StatoViaggio.futuro => 0,
        StatoViaggio.finito => viaggio.giorni,
        StatoViaggio.inCorso => oggi.difference(_giorno(viaggio.dal)).inDays + 1,
      };

  /// Spesa media per giorno passato (null prima della partenza).
  int? get mediaGiornoCent => giorniPassati == 0 ? null : (totaleCent / giorniPassati).round();

  int? get restanteCent => viaggio.budgetCent == null ? null : viaggio.budgetCent! - totaleCent;

  double? get quotaBudget => viaggio.budgetCent == null ? null : totaleCent / viaggio.budgetCent!;

  /// Durante il viaggio: quanto si puo' spendere al giorno da oggi alla fine.
  int? get alGiornoCent {
    final r = restanteCent;
    if (r == null || viaggio.stato(oggi) != StatoViaggio.inCorso) return null;
    final mancano = _giorno(viaggio.al).difference(oggi).inDays + 1;
    return r <= 0 ? 0 : (r / mancano).round();
  }
}

/// Avvisi del budget dei viaggi in corso o appena finiti: all'80% e al 100%.
List<Avviso> avvisiViaggi(Iterable<RiepilogoViaggio> riepiloghi) {
  final out = <Avviso>[];
  for (final r in riepiloghi) {
    final q = r.quotaBudget;
    if (q == null || r.viaggio.stato(r.oggi) == StatoViaggio.futuro) continue;
    final v = r.viaggio;
    if (q >= 1) {
      out.add(
        Avviso(
          chiave: 'viaggio:${v.id}:100',
          tipo: TipoAvviso.budgetSuperato,
          titolo: '${v.nome}: budget superato',
          testo: 'Spesi ${formattaEuro(r.totaleCent)} su ${formattaEuro(v.budgetCent!)} '
              '(${formattaEuro(r.totaleCent - v.budgetCent!)} in più).',
        ),
      );
    } else if (q >= 0.8) {
      final g = r.alGiornoCent;
      final p = (q * 100).floor();
      out.add(
        Avviso(
          chiave: 'viaggio:${v.id}:80',
          tipo: TipoAvviso.budgetQuasi,
          titolo: '${v.nome}: usato ${p < 90 ? "l'" : 'il '}$p% del budget',
          testo: 'Restano ${formattaEuro(r.restanteCent!)}'
              '${g == null ? '' : ', circa ${formattaEuro(g)} al giorno fino alla fine'}.',
        ),
      );
    }
  }
  return out;
}
