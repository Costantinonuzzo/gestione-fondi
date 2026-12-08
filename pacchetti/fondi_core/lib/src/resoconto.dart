import 'dart:typed_data';

import 'xlsx.dart';

const _mesiBrevi = ['gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov', 'dic'];
const _mesiLunghi = [
  'Gennaio',
  'Febbraio',
  'Marzo',
  'Aprile',
  'Maggio',
  'Giugno',
  'Luglio',
  'Agosto',
  'Settembre',
  'Ottobre',
  'Novembre',
  'Dicembre',
];

const senzaCategoria = 'Senza categoria';

/// Una riga del resoconto: un movimento o, se e' diviso, una sua parte.
class RigaResoconto {
  const RigaResoconto({
    required this.data,
    required this.tipo,
    required this.importoCent,
    this.spazio = '',
    this.conto = '',
    this.descrizione = '',
    this.note,
    this.categoria = const [],
    this.contaComeSpesa = true,
    this.scadenza,
  });

  final DateTime data;

  /// entrata, uscita, rimborso o giroconto.
  final String tipo;

  /// Con segno: negativo per le uscite.
  final int importoCent;
  final String spazio;
  final String conto;
  final String descrizione;
  final String? note;

  /// Percorso della categoria: macro, categoria, sottocategoria. Vuoto = senza categoria.
  final List<String> categoria;
  final bool contaComeSpesa;
  final String? scadenza;

  bool get eSpesa => (tipo == 'uscita' || tipo == 'rimborso') && contaComeSpesa;
  bool get eAccantonamento => (tipo == 'uscita' || tipo == 'rimborso') && !contaComeSpesa;
  bool get eEntrata => tipo == 'entrata';
}

class ScadenzaResoconto {
  const ScadenzaResoconto({
    required this.settore,
    required this.nome,
    required this.frequenza,
    required this.importoCent,
    required this.mensileCent,
    this.voce,
    this.prossima,
    this.conto,
    this.stimato = false,
  });
  final String settore;
  final String nome;
  final String? voce;
  final String frequenza;
  final int importoCent;
  final int mensileCent;
  final DateTime? prossima;
  final String? conto;
  final bool stimato;
}

/// Totale di una categoria mese per mese (valori positivi).
class TotaleCategoria {
  TotaleCategoria(this.percorso, int mesi) : perMese = List.filled(mesi, 0);
  final List<String> percorso;
  final List<int> perMese;
  int get totale => perMese.fold(0, (t, v) => t + v);
}

class TotaliMeseResoconto {
  int entrate = 0;
  int spese = 0;
  int accantonato = 0;
  int get uscite => spese + accantonato;
  int get saldo => entrate - uscite;
}

/// Dati di un resoconto su un periodo (da e a compresi).
class Resoconto {
  Resoconto({
    required this.da,
    required this.a,
    required this.spazio,
    required List<RigaResoconto> righe,
    this.scadenze = const [],
    DateTime? creato,
  })  : righe = [
          for (final r in righe)
            if (!r.data.isBefore(_giorno(da)) && !r.data.isAfter(_giorno(a))) r,
        ]..sort((x, y) => x.data.compareTo(y.data)),
        creato = creato ?? DateTime.now();

  final DateTime da;
  final DateTime a;
  final String spazio;
  final List<RigaResoconto> righe;
  final List<ScadenzaResoconto> scadenze;
  final DateTime creato;

  static DateTime _giorno(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Primo giorno di ogni mese del periodo.
  late final List<DateTime> mesi = [
    for (var m = DateTime(da.year, da.month);
        !m.isAfter(DateTime(a.year, a.month));
        m = DateTime(m.year, m.month + 1))
      m,
  ];

  int _indiceMese(DateTime d) => (d.year - da.year) * 12 + d.month - da.month;

  late final List<TotaliMeseResoconto> totaliPerMese = () {
    final t = [for (final _ in mesi) TotaliMeseResoconto()];
    for (final r in righe) {
      final m = t[_indiceMese(r.data)];
      if (r.eEntrata) m.entrate += r.importoCent;
      if (r.eSpesa) m.spese -= r.importoCent;
      if (r.eAccantonamento) m.accantonato -= r.importoCent;
    }
    return t;
  }();

  late final TotaliMeseResoconto totale = () {
    final t = TotaliMeseResoconto();
    for (final m in totaliPerMese) {
      t
        ..entrate += m.entrate
        ..spese += m.spese
        ..accantonato += m.accantonato;
    }
    return t;
  }();

  /// Totali per categoria fino al [livello] indicato (1 = macro, 3 = sottocategoria),
  /// ordinati per macro-categoria piu' pesante e poi per totale.
  List<TotaleCategoria> perCategoria({required bool entrate, int livello = 3}) {
    final perChiave = <String, TotaleCategoria>{};
    for (final r in righe) {
      if (entrate ? !r.eEntrata : !r.eSpesa) continue;
      final percorso = r.categoria.isEmpty ? const [senzaCategoria] : r.categoria;
      final p = [for (var i = 0; i < livello; i++) i < percorso.length ? percorso[i] : ''];
      final t = perChiave.putIfAbsent(p.join('\u0001'), () => TotaleCategoria(p, mesi.length));
      t.perMese[_indiceMese(r.data)] += entrate ? r.importoCent : -r.importoCent;
    }
    final perMacro = <String, int>{};
    for (final t in perChiave.values) {
      perMacro.update(t.percorso.first, (v) => v + t.totale, ifAbsent: () => t.totale);
    }
    return perChiave.values.toList()
      ..sort((x, y) {
        final macro = perMacro[y.percorso.first]!.compareTo(perMacro[x.percorso.first]!);
        if (macro != 0) return macro;
        final stessa = x.percorso.first.compareTo(y.percorso.first);
        if (stessa != 0) return stessa;
        return y.totale.compareTo(x.totale);
      });
  }

  static String meseBreve(DateTime m) => '${_mesiBrevi[m.month - 1]} ${m.year}';
  static String meseLungo(DateTime m) => '${_mesiLunghi[m.month - 1]} ${m.year}';
}

String _data(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

const _tipi = {'entrata': 'Entrata', 'uscita': 'Uscita', 'rimborso': 'Rimborso', 'giroconto': 'Giroconto'};

Cella _intestazione(String t) => Cella.testo(t, stile: Stile.intestazione);
Cella _intestazioneNumero(String t) => Cella.testo(t, stile: Stile.intestazioneNumero);

double _quota(int parte, int totale) => totale == 0 ? 0 : parte / totale;

/// Il file Excel del resoconto: riepilogo, spese per categoria (macro e
/// dettaglio), entrate, movimenti e scadenze.
Uint8List creaResocontoXlsx(Resoconto r, {List<int> Function(List<int>)? comprimi}) {
  return creaXlsx([
    _riepilogo(r),
    _categorie(r, nome: 'Spese per categoria', entrate: false, livello: 1),
    _categorie(r, nome: 'Spese in dettaglio', entrate: false, livello: 3),
    _categorie(r, nome: 'Entrate', entrate: true, livello: 3),
    _movimenti(r),
    if (r.scadenze.isNotEmpty) _scadenze(r),
  ], creato: r.creato, comprimi: comprimi);
}

Foglio _riepilogo(Resoconto r) {
  final f = Foglio('Riepilogo', larghezze: const [38, 16, 16, 16, 18]);
  final t = r.totale;
  final nMesi = r.mesi.length;
  f
    ..riga([const Cella.testo('Resoconto di Gestione Fondi', stile: Stile.titolo)])
    ..riga([Cella.testo('Spazio: ${r.spazio}', stile: Stile.sottotitolo)])
    ..riga([Cella.testo('Periodo: dal ${_data(r.da)} al ${_data(r.a)}', stile: Stile.sottotitolo)])
    ..riga([Cella.testo('Creato il ${_data(r.creato)}', stile: Stile.sottotitolo)])
    ..vuota()
    ..riga([_intestazione('Nel periodo'), _intestazioneNumero('Importo')])
    ..riga([const Cella.testo('Entrate'), Cella.euro(t.entrate)])
    ..riga([const Cella.testo('Uscite'), Cella.euro(t.uscite)])
    ..riga([const Cella.testo('   di cui spese'), Cella.euro(t.spese)])
    ..riga(
        [const Cella.testo('   di cui messi da parte (risparmi, investimenti)'), Cella.euro(t.accantonato)])
    ..riga([
      const Cella.testo('Saldo (entrate meno uscite)', stile: Stile.grassetto),
      Cella.euro(t.saldo, grassetto: true)
    ])
    ..riga([
      const Cella.testo('Quota delle entrate non spesa'),
      Cella.percentuale(_quota(t.entrate - t.spese, t.entrate))
    ])
    ..riga([
      Cella.testo('Spesa media al mese ($nMesi ${nMesi == 1 ? 'mese' : 'mesi'})'),
      Cella.euro((t.spese / nMesi).round())
    ]);
  final fisse = r.scadenze.where((s) => s.mensileCent < 0).fold<int>(0, (a, s) => a + s.mensileCent);
  if (fisse != 0) f.riga([const Cella.testo('Spese fisse al mese (scadenze)'), Cella.euro(-fisse)]);
  f
    ..vuota()
    ..riga([
      _intestazione('Mese'),
      _intestazioneNumero('Entrate'),
      _intestazioneNumero('Uscite'),
      _intestazioneNumero('Saldo'),
      _intestazioneNumero('Quota non spesa'),
    ]);
  for (var i = 0; i < nMesi; i++) {
    final m = r.totaliPerMese[i];
    f.riga([
      Cella.testo(Resoconto.meseLungo(r.mesi[i])),
      Cella.euro(m.entrate),
      Cella.euro(m.uscite),
      Cella.euro(m.saldo),
      Cella.percentuale(_quota(m.entrate - m.spese, m.entrate)),
    ]);
  }
  f.riga([
    const Cella.testo('Totale', stile: Stile.grassetto),
    Cella.euro(t.entrate, grassetto: true),
    Cella.euro(t.uscite, grassetto: true),
    Cella.euro(t.saldo, grassetto: true),
    Cella.percentuale(_quota(t.entrate - t.spese, t.entrate), grassetto: true),
  ]);

  final principali = r.perCategoria(entrate: false, livello: 2)..sort((a, b) => b.totale.compareTo(a.totale));
  if (principali.isNotEmpty) {
    f
      ..vuota()
      ..riga([
        _intestazione('Dove va di più'),
        _intestazioneNumero('Totale'),
        _intestazioneNumero('Sul totale spese')
      ]);
    for (final c in principali.take(10)) {
      f.riga([
        Cella.testo(c.percorso.where((p) => p.isNotEmpty).join(' › ')),
        Cella.euro(c.totale),
        Cella.percentuale(_quota(c.totale, t.spese)),
      ]);
    }
  }
  return f;
}

Foglio _categorie(Resoconto r, {required String nome, required bool entrate, required int livello}) {
  final nomiLivelli = ['Macro-categoria', 'Categoria', 'Sottocategoria'].take(livello).toList();
  final f = Foglio(
    nome,
    larghezze: [
      for (var i = 0; i < livello; i++) livello == 1 ? 30.0 : 24.0,
      for (final _ in r.mesi) 13.0,
      15,
      15,
      12,
    ],
    righeBloccate: 1,
    colonneBloccate: livello,
  );
  final colonne = livello + r.mesi.length + 3;
  f.riga([
    for (final n in nomiLivelli) _intestazione(livello == 1 ? 'Categoria' : n),
    for (final m in r.mesi) _intestazioneNumero(Resoconto.meseBreve(m)),
    _intestazioneNumero('Totale'),
    _intestazioneNumero('Media al mese'),
    _intestazioneNumero('Sul totale'),
  ]);
  final voci = r.perCategoria(entrate: entrate, livello: livello);
  final totale = voci.fold<int>(0, (t, v) => t + v.totale);
  for (final v in voci) {
    f.riga([
      for (final p in v.percorso) Cella.testo(p),
      for (final x in v.perMese) Cella.euro(x),
      Cella.euro(v.totale),
      Cella.euro((v.totale / r.mesi.length).round()),
      Cella.percentuale(_quota(v.totale, totale)),
    ]);
  }
  if (voci.isNotEmpty) f.filtro = (0, voci.length, colonne);
  f.riga([
    const Cella.testo('Totale', stile: Stile.grassetto),
    for (var i = 1; i < livello; i++) null,
    for (var m = 0; m < r.mesi.length; m++)
      Cella.euro(voci.fold<int>(0, (t, v) => t + v.perMese[m]), grassetto: true),
    Cella.euro(totale, grassetto: true),
    Cella.euro((totale / r.mesi.length).round(), grassetto: true),
    Cella.percentuale(totale == 0 ? 0 : 1, grassetto: true),
  ]);
  if (!entrate && r.totale.accantonato != 0) {
    f
      ..vuota()
      ..riga([
        Cella.testo(
          'Non sono contati qui ${(r.totale.accantonato / 100).toStringAsFixed(2).replaceAll('.', ',')} € messi da '
          'parte (risparmi e investimenti) e i giroconti tra i tuoi conti.',
          stile: Stile.sottotitolo,
        ),
      ]);
  }
  return f;
}

Foglio _movimenti(Resoconto r) {
  const titoli = [
    'Data',
    'Spazio',
    'Conto',
    'Descrizione',
    'Macro-categoria',
    'Categoria',
    'Sottocategoria',
    'Tipo',
    'Importo',
    'Scadenza',
    'Note',
  ];
  final f = Foglio(
    'Movimenti',
    larghezze: const [12, 14, 20, 36, 20, 20, 24, 11, 14, 20, 30],
    righeBloccate: 1,
  );
  f.riga([
    for (final t in titoli) t == 'Importo' ? _intestazioneNumero(t) : _intestazione(t),
  ]);
  for (final m in r.righe) {
    final c = m.categoria.isEmpty && m.tipo != 'giroconto' ? const [senzaCategoria] : m.categoria;
    f.riga([
      Cella.data(m.data),
      Cella.testo(m.spazio),
      Cella.testo(m.conto),
      Cella.testo(m.descrizione),
      for (var i = 0; i < 3; i++) Cella.testo(i < c.length ? c[i] : ''),
      Cella.testo(_tipi[m.tipo] ?? m.tipo),
      Cella.euro(m.importoCent),
      Cella.testo(m.scadenza ?? ''),
      Cella.testo(m.note ?? ''),
    ]);
  }
  f.filtro = (0, r.righe.length, titoli.length);
  return f;
}

Foglio _scadenze(Resoconto r) {
  final f = Foglio('Scadenze', larghezze: const [28, 28, 28, 30, 14, 14, 12, 22, 12], righeBloccate: 1);
  const titoli = [
    'Settore',
    'Nome',
    'Voce',
    'Ogni quanto',
    'Importo',
    'Al mese',
    'Prossima',
    'Conto',
    'Variabile',
  ];
  f.riga([
    for (final t in titoli) t == 'Importo' || t == 'Al mese' ? _intestazioneNumero(t) : _intestazione(t),
  ]);
  for (final s in r.scadenze) {
    f.riga([
      Cella.testo(s.settore),
      Cella.testo(s.nome),
      Cella.testo(s.voce ?? ''),
      Cella.testo(s.frequenza),
      Cella.euro(s.importoCent),
      Cella.euro(s.mensileCent),
      if (s.prossima != null) Cella.data(s.prossima!) else const Cella.testo(''),
      Cella.testo(s.conto ?? ''),
      Cella.testo(s.stimato ? 'Sì' : 'No'),
    ]);
  }
  f.filtro = (0, r.scadenze.length, titoli.length);
  final spese = r.scadenze.where((s) => s.mensileCent < 0).fold<int>(0, (t, s) => t + s.mensileCent);
  final entrate = r.scadenze.where((s) => s.mensileCent > 0).fold<int>(0, (t, s) => t + s.mensileCent);
  f.vuota();
  f.riga([
    const Cella.testo('Spese fisse al mese', stile: Stile.grassetto),
    null,
    null,
    null,
    null,
    Cella.euro(spese, grassetto: true)
  ]);
  if (entrate != 0) {
    f.riga([
      const Cella.testo('Entrate fisse al mese', stile: Stile.grassetto),
      null,
      null,
      null,
      null,
      Cella.euro(entrate, grassetto: true),
    ]);
  }
  return f;
}

/// Periodo di un resoconto di [mesi] mesi: fino a [oggi] compreso il mese in
/// corso, oppure solo mesi chiusi (fino alla fine del mese scorso).
(DateTime, DateTime) periodoResoconto(int mesi, {required DateTime oggi, bool meseInCorso = true}) {
  if (meseInCorso) {
    return (DateTime(oggi.year, oggi.month - (mesi - 1)), DateTime(oggi.year, oggi.month, oggi.day));
  }
  return (DateTime(oggi.year, oggi.month - mesi), DateTime(oggi.year, oggi.month, 0));
}
