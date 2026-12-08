/// Divisione delle spese di coppia: chi ha messo quanto nei soldi comuni e
/// chi deve quanto all'altro, secondo le quote concordate.
///
/// Contano come contributo di una persona:
/// - i versamenti sul conto comune (+) e i prelievi dal conto comune verso di lei (-),
///   riconosciuti dal nome nei bonifici o indicati a mano;
/// - le spese di coppia pagate con un suo conto personale (+);
/// - le sue spese personali pagate col conto comune (-);
/// - i pareggi: chi paga l'altro (+), chi riceve (-).
/// Ognuno dovrebbe aver messo la sua quota del totale: la differenza e' il
/// credito (o il debito) verso l'altro.
library;

import 'dart:convert';

String _normalizza(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9À-Ü]+'), ' ').trim();

class PersonaCoppia {
  const PersonaCoppia({required this.id, required this.nome, required this.quota, this.nomeBanca});

  final String id;

  /// Nome da mostrare ("Tu", o il nome dell'altra persona).
  final String nome;

  /// Quota delle spese comuni, tra 0 e 1.
  final double quota;

  /// Come compare la persona nei bonifici (es. "MARIO ROSSI").
  final String? nomeBanca;

  /// Vero se [testo] (controparte o descrizione di un bonifico) nomina questa persona.
  bool nominataIn(String testo) {
    final n = nomeBanca == null ? '' : _normalizza(nomeBanca!);
    if (n.length < 3) return false;
    // "MARIO ROSSI & ANNA BIANCHI" e' il conto cointestato, non una persona
    if (testo.contains('&')) return false;
    return ' ${_normalizza(testo)} '.contains(' $n ');
  }
}

/// Quote normalizzate: se mancano o non sommano a 1, parti uguali.
List<PersonaCoppia> conQuoteValide(List<PersonaCoppia> persone) {
  final somma = persone.fold<double>(0, (s, p) => s + p.quota);
  if (persone.isEmpty) return persone;
  if (somma <= 0 || persone.any((p) => p.quota < 0)) {
    return [
      for (final p in persone)
        PersonaCoppia(id: p.id, nome: p.nome, quota: 1 / persone.length, nomeBanca: p.nomeBanca)
    ];
  }
  return [
    for (final p in persone)
      PersonaCoppia(id: p.id, nome: p.nome, quota: p.quota / somma, nomeBanca: p.nomeBanca)
  ];
}

/// Movimento di un conto dello spazio di coppia.
class MovimentoComune {
  const MovimentoComune({
    required this.id,
    required this.data,
    required this.importoCent,
    required this.tipo,
    required this.descrizione,
    this.pagatoDa,
  });

  final String id;
  final DateTime data;
  final int importoCent;

  /// uscita | entrata | giroconto | rimborso
  final String tipo;
  final String descrizione;

  /// Per un'entrata: chi l'ha versata, se indicato a mano.
  final String? pagatoDa;
}

/// Voce registrata a mano nello spazio di coppia.
class VoceDivisione {
  const VoceDivisione({
    required this.id,
    required this.tipo,
    required this.userId,
    required this.importoCent,
    required this.data,
    this.versoUserId,
    this.descrizione,
  });

  final String id;

  /// spesa_condivisa | spesa_personale | pareggio
  final String tipo;
  final String userId;
  final String? versoUserId;

  /// Sempre positivo.
  final int importoCent;
  final DateTime data;
  final String? descrizione;
}

enum TipoContributo { versamento, prelievo, spesaCondivisa, spesaPersonale, pareggioDato, pareggioRicevuto }

class Contributo {
  const Contributo(this.personaId, this.tipo, this.importoCent, this.data, this.descrizione, this.origineId);
  final String personaId;
  final TipoContributo tipo;

  /// Con segno: positivo aumenta quanto la persona ha messo.
  final int importoCent;
  final DateTime data;
  final String descrizione;

  /// Movimento o voce da cui nasce.
  final String origineId;
}

/// Come pareggiare: [da] da' [importoCent] ad [a], oppure versa
/// [versamentoComuneCent] sul conto comune.
class Pareggio {
  const Pareggio(this.da, this.a, this.importoCent, this.versamentoComuneCent);
  final PersonaCoppia da;
  final PersonaCoppia a;
  final int importoCent;
  final int versamentoComuneCent;
}

class BilancioCoppia {
  BilancioCoppia._(this.persone, this.contributi, this.daAttribuire);

  factory BilancioCoppia.calcola({
    required List<PersonaCoppia> persone,
    required List<MovimentoComune> movimenti,
    required List<VoceDivisione> voci,
    DateTime? dal,
    DateTime? al,
  }) {
    final valide = conQuoteValide(persone);
    final ids = {for (final p in valide) p.id};
    bool nelPeriodo(DateTime d) =>
        (dal == null || !d.isBefore(DateTime(dal.year, dal.month, dal.day))) &&
        (al == null || !d.isAfter(DateTime(al.year, al.month, al.day)));

    final contributi = <Contributo>[];
    final daAttribuire = <MovimentoComune>[];
    for (final m in movimenti) {
      if (!nelPeriodo(m.data) || m.tipo == 'rimborso') continue;
      if (m.importoCent > 0) {
        if (m.tipo != 'entrata' && m.tipo != 'giroconto') continue;
        final chi = ids.contains(m.pagatoDa)
            ? m.pagatoDa
            : valide.where((p) => p.nominataIn(m.descrizione)).map((p) => p.id).singleOrNull;
        if (chi == null) {
          daAttribuire.add(m);
        } else {
          contributi
              .add(Contributo(chi, TipoContributo.versamento, m.importoCent, m.data, m.descrizione, m.id));
        }
      } else if (m.tipo == 'giroconto' || m.tipo == 'uscita') {
        // bonifico dal conto comune a una delle due persone
        final chi = valide.where((p) => p.nominataIn(m.descrizione)).map((p) => p.id).singleOrNull;
        if (chi != null) {
          contributi
              .add(Contributo(chi, TipoContributo.prelievo, m.importoCent, m.data, m.descrizione, m.id));
        }
      }
    }
    for (final v in voci) {
      if (!nelPeriodo(v.data) || !ids.contains(v.userId) || v.importoCent <= 0) continue;
      final descrizione = v.descrizione ?? '';
      switch (v.tipo) {
        case 'spesa_condivisa':
          contributi.add(
              Contributo(v.userId, TipoContributo.spesaCondivisa, v.importoCent, v.data, descrizione, v.id));
        case 'spesa_personale':
          contributi.add(
              Contributo(v.userId, TipoContributo.spesaPersonale, -v.importoCent, v.data, descrizione, v.id));
        case 'pareggio':
          if (!ids.contains(v.versoUserId) || v.versoUserId == v.userId) continue;
          contributi
            ..add(Contributo(v.userId, TipoContributo.pareggioDato, v.importoCent, v.data, descrizione, v.id))
            ..add(Contributo(
                v.versoUserId!, TipoContributo.pareggioRicevuto, -v.importoCent, v.data, descrizione, v.id));
      }
    }
    contributi.sort((a, b) => b.data.compareTo(a.data));
    daAttribuire.sort((a, b) => b.data.compareTo(a.data));
    return BilancioCoppia._(valide, contributi, daAttribuire);
  }

  /// Persone con quote valide (sommano a 1).
  final List<PersonaCoppia> persone;
  final List<Contributo> contributi;

  /// Entrate del conto comune di cui non si sa chi le ha versate.
  final List<MovimentoComune> daAttribuire;

  int messoDa(String personaId) =>
      contributi.where((c) => c.personaId == personaId).fold(0, (t, c) => t + c.importoCent);

  int get totale => contributi.fold(0, (t, c) => t + c.importoCent);

  /// Quanto avrebbe dovuto mettere secondo la sua quota.
  int quotaDi(String personaId) {
    final p = persone.where((p) => p.id == personaId).firstOrNull;
    return p == null ? 0 : (totale * p.quota).round();
  }

  /// Positivo: ha messo piu' della sua quota (l'altro gli deve la differenza).
  int differenza(String personaId) => messoDa(personaId) - quotaDi(personaId);

  /// Per due persone: chi deve a chi. Null se sono in pari (entro 1 euro).
  Pareggio? get pareggio {
    if (persone.length != 2) return null;
    final (a, b) = (persone[0], persone[1]);
    final d = differenza(a.id);
    if (d.abs() < 100) return null;
    final creditore = d > 0 ? a : b;
    final debitore = d > 0 ? b : a;
    final importo = d.abs();
    // versando sul conto comune, anche la sua quota del versamento conta
    final versamento = creditore.quota <= 0 ? importo : (importo / creditore.quota).round();
    return Pareggio(debitore, creditore, importo, versamento);
  }
}

/// Quota (percentuale da 0 a 100, con un decimale) di chi guadagna [mioCent]
/// quando l'altra persona guadagna [altroCent]: le spese comuni in proporzione
/// ai redditi. Senza redditi, meta' a testa.
double quotaDaRedditi(int mioCent, int altroCent) {
  final m = mioCent < 0 ? 0 : mioCent, a = altroCent < 0 ? 0 : altroCent;
  if (m + a == 0) return 50;
  return (m * 1000 / (m + a)).round() / 10;
}

/// Una spesa comune: dal conto comune (con la sua macro-categoria) o pagata
/// da una persona per la coppia.
class SpesaComune {
  const SpesaComune(this.data, this.importoCent, this.categoria);
  final DateTime data;

  /// Positivo; negativo per un rimborso.
  final int importoCent;
  final String categoria;
}

/// Resoconto di un mese della coppia: quanto avete speso insieme, dove, chi
/// ha messo cosa e come siete messi ad oggi.
class ResocontoCoppia {
  const ResocontoCoppia({
    required this.mese,
    required this.speseCent,
    required this.speseMesePrimaCent,
    required this.perCategoria,
    required this.persone,
    required this.messo,
    required this.pareggio,
  });

  /// Primo giorno del mese.
  final DateTime mese;
  final int speseCent;
  final int speseMesePrimaCent;

  /// Dalla categoria piu' cara.
  final List<(String, int)> perCategoria;
  final List<PersonaCoppia> persone;

  /// Quanto ha messo ciascuno nel mese (versamenti, spese per la coppia...).
  final Map<String, int> messo;

  /// Chi deve a chi, considerando tutto fino ad oggi.
  final Pareggio? pareggio;

  /// Variazione sul mese prima (0,1 = +10%), se il mese prima ci sono spese.
  double? get variazione => speseMesePrimaCent <= 0 ? null : speseCent / speseMesePrimaCent - 1;

  bool get vuoto => speseCent == 0 && messo.values.every((v) => v == 0);
}

ResocontoCoppia resocontoCoppia({
  required DateTime mese,
  required List<SpesaComune> spese,
  required BilancioCoppia delMese,
  required BilancioCoppia daSempre,
}) {
  final inizio = DateTime(mese.year, mese.month);
  final prima = DateTime(mese.year, mese.month - 1);
  bool nel(DateTime d, DateTime m) => d.year == m.year && d.month == m.month;
  var totale = 0, totalePrima = 0;
  final categorie = <String, int>{};
  for (final s in spese) {
    if (nel(s.data, inizio)) {
      totale += s.importoCent;
      categorie.update(s.categoria, (v) => v + s.importoCent, ifAbsent: () => s.importoCent);
    } else if (nel(s.data, prima)) {
      totalePrima += s.importoCent;
    }
  }
  return ResocontoCoppia(
    mese: inizio,
    speseCent: totale,
    speseMesePrimaCent: totalePrima,
    perCategoria: [
      for (final e in categorie.entries)
        if (e.value > 0) (e.key, e.value),
    ]..sort((a, b) => b.$2.compareTo(a.$2)),
    persone: delMese.persone,
    messo: {for (final p in delMese.persone) p.id: delMese.messoDa(p.id)},
    pareggio: daSempre.pareggio,
  );
}

/// Regola delle spese di coppia automatiche: le spese pagate con un conto
/// personale che corrispondono (una categoria col suo ramo, una scadenza o un
/// testo nella descrizione) diventano spese di coppia da sole, divise con le
/// quote della coppia. Sta nella tabella delle regole dello spazio di coppia,
/// con azioni {"coppia": "spesa_condivisa"}.
class RegolaCoppia {
  const RegolaCoppia({
    required this.id,
    required this.spaceId,
    required this.dal,
    this.categoryId,
    this.recurrenceId,
    this.testo,
  });

  final String id;
  final String spaceId;

  /// Categoria (con tutte le sottocategorie).
  final String? categoryId;

  /// Scadenza a cui il movimento e' collegato.
  final String? recurrenceId;

  /// Testo da cercare nella descrizione.
  final String? testo;

  /// Vale per i movimenti da questo giorno in poi.
  final DateTime dal;

  static const azione = 'spesa_condivisa';

  static RegolaCoppia? daRiga(Map<String, Object?> riga) {
    Map<String, Object?> json(Object? v) {
      if (v is Map<String, Object?>) return v;
      if (v is String && v.isNotEmpty) {
        try {
          final d = jsonDecode(v);
          if (d is Map<String, Object?>) return d;
        } on FormatException {
          return const {};
        }
      }
      return const {};
    }

    final a = json(riga['azioni']);
    if (a['coppia'] != azione) return null;
    final c = json(riga['condizioni']);
    final dal = DateTime.tryParse('${c['dal']}');
    String? testo(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    final r = RegolaCoppia(
      id: riga['id'] as String,
      spaceId: riga['space_id'] as String,
      dal: dal ?? DateTime(2000),
      categoryId: testo(c['category_id']),
      recurrenceId: testo(c['recurrence_id']),
      testo: testo(c['testo']),
    );
    return r.categoryId == null && r.recurrenceId == null && r.testo == null ? null : r;
  }

  Map<String, Object?> get condizioni => {
        if (categoryId != null) 'category_id': categoryId,
        if (recurrenceId != null) 'recurrence_id': recurrenceId,
        if (testo != null) 'testo': testo,
        'dal': '${dal.year.toString().padLeft(4, '0')}-${dal.month.toString().padLeft(2, '0')}-'
            '${dal.day.toString().padLeft(2, '0')}',
      };

  /// Vero se il movimento (data, categorie col loro ramo, scadenza, descrizione) rientra nella regola.
  bool corrisponde({
    required DateTime data,
    required Set<String> categorie,
    String? recurrenceId,
    required String descrizione,
  }) {
    if (DateTime(data.year, data.month, data.day).isBefore(DateTime(dal.year, dal.month, dal.day))) {
      return false;
    }
    if (categoryId != null) return categorie.contains(categoryId);
    if (this.recurrenceId != null) return recurrenceId == this.recurrenceId;
    final t = _normalizza(testo ?? '');
    return t.isNotEmpty && _normalizza(descrizione).contains(t);
  }
}
