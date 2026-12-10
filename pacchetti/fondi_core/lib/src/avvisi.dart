/// Avvisi sui movimenti appena arrivati e sui budget del mese:
/// spese grandi, spese sul conto cointestato, possibili addebiti doppi,
/// budget all'80% o superati, il riepilogo dei movimenti nuovi e quello
/// della settimana.
library;

import 'giorni.dart';
import 'coppia.dart';
import 'denaro.dart';
import 'piani.dart';
import 'promemoria.dart' show idNotifica;
import 'ricorrenze.dart' show nomeMese;

enum TipoAvviso {
  nuoviMovimenti,
  spesaGrande,
  spesaCointestato,
  addebitoDoppio,
  budgetQuasi,
  budgetSuperato,
  resocontoCoppia,
  riepilogoSettimana,
  promemoriaAmico,
  garanzia,
  primaIRisparmi,
  riepilogoMese,
}

class Avviso {
  const Avviso({required this.chiave, required this.tipo, required this.titolo, required this.testo});

  /// Unica per avviso: serve a non mostrarlo due volte.
  final String chiave;
  final TipoAvviso tipo;
  final String titolo;
  final String testo;

  /// Numero stabile per il sistema delle notifiche.
  int get id => idNotifica(chiave);

  @override
  String toString() => 'Avviso($chiave, $titolo, $testo)';
}

/// Un movimento come serve agli avvisi.
class MovimentoAvviso {
  const MovimentoAvviso({
    required this.id,
    required this.accountId,
    required this.conto,
    required this.data,
    required this.importoCent,
    required this.descrizione,
    required this.tipo,
    this.cointestato = false,
    this.daBanca = false,
    this.diAltri = false,
    this.chi,
    this.scadenza = false,
  });

  final String id;
  final String accountId;

  /// Nome del conto, per il testo dell'avviso.
  final String conto;
  final DateTime data;

  /// Negativo per le uscite.
  final int importoCent;
  final String descrizione;

  /// uscita | entrata | giroconto | rimborso
  final String tipo;

  /// Conto dello spazio di coppia.
  final bool cointestato;

  /// Arrivato dalla banca o da un estratto conto (non inserito a mano).
  final bool daBanca;

  /// Inserito o importato dall'altra persona dello spazio.
  final bool diAltri;

  /// Nome di chi l'ha inserito, se e' l'altra persona.
  final String? chi;

  /// Pagamento di una scadenza nota (bolletta, abbonamento...).
  final bool scadenza;

  bool get uscita => tipo == 'uscita' && importoCent < 0;
}

/// Soglie scelte dall'utente su questo dispositivo.
class SoglieAvvisi {
  const SoglieAvvisi({
    this.nuoviMovimenti = true,
    this.spesaGrandeCent = 15000,
    this.cointestatoCent = 5000,
    this.addebitiDoppi = true,
    this.budget = true,
    this.resocontoCoppia = true,
    this.riepilogoSettimana = true,
    this.amici = true,
    this.garanzie = true,
    this.risparmi = true,
    this.riepilogoMese = true,
  });

  final bool nuoviMovimenti;

  /// Spese da questo importo in su (positivo); 0 = nessun avviso.
  final int spesaGrandeCent;

  /// Spese dell'altra persona sul conto cointestato da questo importo in su; 0 = nessun avviso.
  final int cointestatoCent;
  final bool addebitiDoppi;
  final bool budget;

  /// A inizio mese il resoconto di coppia del mese finito.
  final bool resocontoCoppia;

  /// La domenica sera il riepilogo della settimana.
  final bool riepilogoSettimana;

  /// Promemoria dei soldi da ricevere (o da dare) agli amici.
  final bool amici;

  /// Garanzie dei prodotti che stanno per scadere.
  final bool garanzie;

  /// All'arrivo dello stipendio, quanto mettere da parte secondo il piano.
  final bool risparmi;

  /// Il primo del mese il riepilogo del mese finito.
  final bool riepilogoMese;
}

/// Sotto questo importo due pagamenti uguali sono normali (caffe', parcheggio...).
const minimoAddebitoDoppioCent = 1000;

String _normalizza(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

String _breve(String s, [int max = 40]) => s.length <= max ? s : '${s.substring(0, max - 1)}…';

String _giorno(DateTime d) => '${d.day}/${d.month}';

/// Avvisi per i movimenti [nuovi] (non ancora valutati). [recenti] sono i
/// movimenti degli ultimi giorni gia' presenti, per riconoscere gli addebiti doppi.
List<Avviso> avvisiMovimenti({
  required List<MovimentoAvviso> nuovi,
  List<MovimentoAvviso> recenti = const [],
  SoglieAvvisi soglie = const SoglieAvvisi(),
  bool riepilogoNuovi = true,
}) {
  final out = <Avviso>[];
  final segnalati = <String>{};

  for (final m in nuovi) {
    if (!m.uscita) continue;
    final importo = -m.importoCent;
    final dove = m.conto.isEmpty ? '' : ' · ${m.conto}';
    if (m.cointestato && m.diAltri && soglie.cointestatoCent > 0 && importo >= soglie.cointestatoCent) {
      out.add(
        Avviso(
          chiave: 'cointestato:${m.id}',
          tipo: TipoAvviso.spesaCointestato,
          titolo: 'Spesa sul conto cointestato: ${formattaEuro(importo)}',
          testo: '${_breve(m.descrizione)}${m.chi == null ? '' : ' · ${m.chi}'}$dove',
        ),
      );
      segnalati.add(m.id);
    } else if (!m.scadenza && soglie.spesaGrandeCent > 0 && importo >= soglie.spesaGrandeCent) {
      out.add(
        Avviso(
          chiave: 'grande:${m.id}',
          tipo: TipoAvviso.spesaGrande,
          titolo: 'Spesa di ${formattaEuro(importo)}',
          testo: '${_breve(m.descrizione)}$dove',
        ),
      );
      segnalati.add(m.id);
    }
  }

  if (soglie.addebitiDoppi) {
    final tutti = [...recenti, ...nuovi];
    final visti = <String>{};
    for (final m in nuovi) {
      if (!m.uscita || -m.importoCent < minimoAddebitoDoppioCent || m.scadenza || !visti.add(m.id)) continue;
      final testo = _normalizza(m.descrizione);
      final gemello = tutti.where(
        (x) =>
            x.id != m.id &&
            x.uscita &&
            x.accountId == m.accountId &&
            x.importoCent == m.importoCent &&
            _normalizza(x.descrizione) == testo &&
            giorniTra(m.data, x.data).abs() <= 2,
      );
      if (gemello.isEmpty) continue;
      final altro = gemello.first;
      // la coppia si segnala una sola volta
      final coppia = [m.id, altro.id]..sort();
      final chiave = 'doppio:${coppia.join(':')}';
      if (out.any((a) => a.chiave == chiave)) continue;
      final (prima, dopo) = altro.data.isAfter(m.data) ? (m.data, altro.data) : (altro.data, m.data);
      out.add(
        Avviso(
          chiave: chiave,
          tipo: TipoAvviso.addebitoDoppio,
          titolo: 'Possibile addebito doppio',
          testo: '${_breve(m.descrizione)}: ${formattaEuro(-m.importoCent)} il ${_giorno(prima)} '
              'e il ${_giorno(dopo)}${m.conto.isEmpty ? '' : ' · ${m.conto}'}',
        ),
      );
    }
  }

  if (riepilogoNuovi && soglie.nuoviMovimenti) {
    final daMostrare = [
      for (final m in nuovi)
        if (m.daBanca && m.tipo != 'giroconto' && !segnalati.contains(m.id)) m,
    ]..sort((a, b) => a.importoCent.compareTo(b.importoCent));
    if (daMostrare.isNotEmpty) {
      final n = daMostrare.length;
      final righe = [
        for (final m in daMostrare.take(3)) '${formattaEuro(m.importoCent)} ${_breve(m.descrizione, 28)}',
        if (n > 3) 'e altri ${n - 3}',
      ];
      final ids = [for (final m in daMostrare) m.id]..sort();
      out.add(
        Avviso(
          chiave: 'nuovi:${ids.first}:${ids.last}:$n',
          tipo: TipoAvviso.nuoviMovimenti,
          titolo: n == 1 ? '1 movimento nuovo' : '$n movimenti nuovi',
          testo: righe.join(' · '),
        ),
      );
    }
  }
  return out;
}

/// Un limite di budget del mese con la sua spesa.
class BudgetAvviso {
  const BudgetAvviso({required this.id, required this.nome, required this.andamento, this.spazio});
  final String id;
  final String nome;

  /// Nome dello spazio di coppia, se il budget e' di coppia.
  final String? spazio;
  final AndamentoBudget andamento;
}

/// Avvisi per i budget del mese [mese] arrivati all'80% o superati.
/// La chiave contiene mese e soglia: ogni soglia si segnala una volta al mese.
List<Avviso> avvisiBudget(List<BudgetAvviso> budget, {required DateTime mese}) {
  final m = '${mese.year}-${mese.month.toString().padLeft(2, '0')}';
  final out = <Avviso>[];
  for (final b in budget) {
    final a = b.andamento;
    if (a.limiteCent <= 0) continue;
    final dove = b.spazio == null ? '' : ' (${b.spazio})';
    if (a.spesoCent > a.limiteCent) {
      out.add(
        Avviso(
          chiave: 'budget:${b.id}:$m:100',
          tipo: TipoAvviso.budgetSuperato,
          titolo: 'Budget superato: ${b.nome}$dove',
          testo: 'Spesi ${formattaEuro(a.spesoCent)} su ${formattaEuro(a.limiteCent)}, '
              '${formattaEuro(-a.restanteCent)} oltre il limite',
        ),
      );
    } else if (a.spesoCent * 10 >= a.limiteCent * 8) {
      out.add(
        Avviso(
          chiave: 'budget:${b.id}:$m:80',
          tipo: TipoAvviso.budgetQuasi,
          titolo: 'Budget al ${(a.quota * 100).floor()}%: ${b.nome}$dove',
          testo: 'Restano ${formattaEuro(a.restanteCent)} su ${formattaEuro(a.limiteCent)} per questo mese',
        ),
      );
    }
  }
  return out;
}

/// Avviso di inizio mese col resoconto di coppia del mese finito; null se
/// quel mese non c'e' nulla da raccontare. [io] e' l'id di chi lo riceve.
Avviso? avvisoResocontoCoppia(ResocontoCoppia r, {required String io}) {
  if (r.vuoto) return null;
  final mese = nomeMese(r.mese.month);
  final v = r.variazione;
  final p = r.pareggio;
  final righe = [
    'Avete speso ${formattaEuro(r.speseCent)} insieme'
        '${v == null ? '' : ' (${v >= 0 ? '+' : ''}${(v * 100).round()}% su ${nomeMese(r.mese.month == 1 ? 12 : r.mese.month - 1)})'}.',
    if (p == null)
      'Siete in pari.'
    else if (p.da.id == io)
      'Ad oggi devi ${formattaEuro(p.importoCent)} a ${p.a.nome}.'
    else
      'Ad oggi ${p.da.nome} ti deve ${formattaEuro(p.importoCent)}.',
  ];
  final chiave = 'coppia:${r.mese.year}-${r.mese.month.toString().padLeft(2, '0')}';
  return Avviso(
    chiave: chiave,
    tipo: TipoAvviso.resocontoCoppia,
    titolo: 'Resoconto di coppia di $mese',
    testo: righe.join(' '),
  );
}

/// Quello che serve al riepilogo della settimana (da lunedi' a domenica).
class RiepilogoSettimana {
  const RiepilogoSettimana({
    required this.lunedi,
    required this.spesoCent,
    required this.spesoPrimaCent,
    this.entrateCent = 0,
    this.categorie = const [],
    this.prossime = const [],
    this.budgetSuperati = 0,
    this.budgetAttenzione = 0,
  });

  final DateTime lunedi;

  /// Spese della settimana (positivo, giroconti esclusi).
  final int spesoCent;

  /// Spese della settimana prima.
  final int spesoPrimaCent;
  final int entrateCent;

  /// Categorie con piu' spesa nella settimana (nome, centesimi), dalla piu' pesante.
  final List<(String, int)> categorie;

  /// Spese in arrivo nei 7 giorni dopo (nome, data, centesimi positivi), in ordine di data.
  final List<(String, DateTime, int)> prossime;
  final int budgetSuperati;
  final int budgetAttenzione;

  /// Variazione rispetto alla settimana prima (0.1 = +10%); null se prima non c'era nulla.
  double? get variazione => spesoPrimaCent <= 0 ? null : (spesoCent - spesoPrimaCent) / spesoPrimaCent;
}

const _giorniSettimana = ['lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica'];

/// Lunedi' della settimana da riassumere a [adesso]: la domenica dalle 18 e il
/// lunedi' fino a mezzogiorno (se la domenica il telefono non ha controllato);
/// null negli altri momenti.
DateTime? settimanaDaRiassumere(DateTime adesso) {
  final oggi = DateTime(adesso.year, adesso.month, adesso.day);
  return switch (adesso.weekday) {
    DateTime.sunday when adesso.hour >= 18 => DateTime(oggi.year, oggi.month, oggi.day - 6),
    DateTime.monday when adesso.hour < 12 => DateTime(oggi.year, oggi.month, oggi.day - 7),
    _ => null,
  };
}

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Avviso col riepilogo della settimana; null se non c'e' nulla da dire.
Avviso? avvisoRiepilogoSettimana(RiepilogoSettimana r) {
  if (r.spesoCent <= 0 && r.entrateCent <= 0 && r.prossime.isEmpty) return null;
  final v = r.variazione;
  final righe = <String>[
    if (r.spesoCent <= 0)
      'Nessuna spesa questa settimana.'
    else
      'Hai speso ${formattaEuro(r.spesoCent)}'
          '${v == null ? '' : ' (${v >= 0 ? '+' : ''}${(v * 100).round()}% sulla settimana prima)'}.',
    if (r.categorie.isNotEmpty)
      'Di più: ${r.categorie.take(2).map((c) => '${c.$1} ${formattaEuro(c.$2)}').join(', ')}.',
    if (r.entrateCent > 0) 'Entrate: ${formattaEuro(r.entrateCent)}.',
    if (r.budgetSuperati > 0 || r.budgetAttenzione > 0)
      'Budget: ${[
        if (r.budgetSuperati > 0) r.budgetSuperati == 1 ? '1 superato' : '${r.budgetSuperati} superati',
        if (r.budgetAttenzione > 0)
          r.budgetAttenzione == 1 ? '1 quasi al limite' : '${r.budgetAttenzione} quasi al limite',
      ].join(', ')}.',
    if (r.prossime.isNotEmpty)
      'In arrivo: ${[
        for (final p in r.prossime.take(3))
          '${p.$1} ${formattaEuro(p.$3)} ${_giorniSettimana[p.$2.weekday - 1]}',
        if (r.prossime.length > 3) 'e altre ${r.prossime.length - 3}',
      ].join(', ')}.',
  ];
  return Avviso(
    chiave: 'settimana:${_data(r.lunedi)}',
    tipo: TipoAvviso.riepilogoSettimana,
    titolo: r.spesoCent > 0 ? 'La tua settimana: ${formattaEuro(r.spesoCent)} di spese' : 'La tua settimana',
    testo: righe.join(' '),
  );
}

/// Quello che serve al riepilogo del mese finito.
class RiepilogoMese {
  const RiepilogoMese({
    required this.mese,
    required this.entrateCent,
    required this.usciteCent,
    this.usciteMesePrimaCent = 0,
    this.messiDaParteCent = 0,
    this.interessiCent = 0,
    this.categorie = const [],
  });

  /// Primo giorno del mese riassunto.
  final DateTime mese;
  final int entrateCent;

  /// Spese (positivo, senza giroconti e soldi messi da parte).
  final int usciteCent;
  final int usciteMesePrimaCent;

  /// Spostati su risparmi e investimenti nel mese.
  final int messiDaParteCent;

  /// Interessi dei conti deposito (netti) arrivati nel mese.
  final int interessiCent;

  /// Categorie con piu' spesa (nome, centesimi), dalla piu' pesante.
  final List<(String, int)> categorie;

  int get restatoCent => entrateCent - usciteCent;

  /// Variazione delle spese sul mese prima (0.1 = +10%); null se prima non c'era nulla.
  double? get variazione =>
      usciteMesePrimaCent <= 0 ? null : (usciteCent - usciteMesePrimaCent) / usciteMesePrimaCent;
}

/// Giorni del mese nuovo in cui arriva il riepilogo del mese finito (se il
/// primo il telefono non ha controllato).
const giorniRiepilogoMese = 5;

/// Mese da riassumere a [adesso]: il primo del mese dalle 9 e fino al giorno
/// [giorniRiepilogoMese]; null negli altri momenti.
DateTime? meseDaRiassumere(DateTime adesso) {
  if (adesso.day > giorniRiepilogoMese || (adesso.day == 1 && adesso.hour < 9)) return null;
  return DateTime(adesso.year, adesso.month - 1);
}

const _nomiMesi = [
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

/// Avviso col riepilogo del mese finito; null se nel mese non e' successo nulla.
Avviso? avvisoRiepilogoMese(RiepilogoMese r) {
  if (r.entrateCent <= 0 && r.usciteCent <= 0 && r.messiDaParteCent <= 0 && r.interessiCent <= 0) return null;
  final nome = _nomiMesi[r.mese.month - 1];
  final prima = _nomiMesi[DateTime(r.mese.year, r.mese.month - 1).month - 1];
  final v = r.variazione;
  final restato = r.restatoCent;
  final righe = <String>[
    'Entrate ${formattaEuro(r.entrateCent)}, spese ${formattaEuro(r.usciteCent)}'
        '${v == null ? '' : ' (${v >= 0 ? '+' : ''}${(v * 100).round()}% su $prima)'}.',
    if (r.messiDaParteCent > 0) 'Messi da parte ${formattaEuro(r.messiDaParteCent)}.',
    if (r.interessiCent > 0) 'Interessi del deposito ${formattaEuro(r.interessiCent)}.',
    if (r.categorie.isNotEmpty)
      'Di più: ${r.categorie.take(2).map((c) => '${c.$1} ${formattaEuro(c.$2)}').join(', ')}.',
  ];
  final titolo = restato >= 0
      ? 'Il tuo $nome: ti sono rimasti ${formattaEuro(restato)}'
      : 'Il tuo $nome: hai speso ${formattaEuro(-restato)} più delle entrate';
  return Avviso(
    chiave: 'mese:${r.mese.year}-${r.mese.month.toString().padLeft(2, '0')}',
    tipo: TipoAvviso.riepilogoMese,
    titolo: titolo,
    testo: righe.join(' '),
  );
}
