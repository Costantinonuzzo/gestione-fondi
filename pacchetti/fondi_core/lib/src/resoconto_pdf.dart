/// Il resoconto in PDF, da leggere o stampare: totali del periodo, mese per
/// mese, dove sono andati i soldi, le spese piu' grandi e le entrate.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'denaro.dart';
import 'pdf.dart';
import 'resoconto.dart';

const _blu = ColorePdf(0x257DE0); // entrate (come nei grafici dell'app)
const _arancio = ColorePdf(0xF47230); // spese

const _margine = 48.0;
const _larghezza = PaginaPdf.larghezza - 2 * _margine;
const _fondoPagina = PaginaPdf.altezza - 64;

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

String _due(int v) => v.toString().padLeft(2, '0');
String _data(DateTime d) => '${_due(d.day)}/${_due(d.month)}/${d.year}';

/// "Resoconto di novembre 2026", "Resoconto del 2026" o "Resoconto da gen 2026 a mar 2026".
String titoloResoconto(DateTime da, DateTime a) {
  if (da.year == a.year && da.month == a.month) return 'Resoconto di ${_mesi[da.month - 1]} ${da.year}';
  if (da.year == a.year && da.month == 1 && a.month == 12) return 'Resoconto del ${da.year}';
  return 'Resoconto da ${Resoconto.meseBreve(da)} a ${Resoconto.meseBreve(a)}';
}

/// Importo senza centesimi per assi e grafici ("1.250 €").
String _euroTondo(int cent) {
  final s = formattaEuro((cent / 100).round() * 100);
  return s.replaceFirst(',00', '');
}

String _percento(double q) => '${(q * 100).round()}%';

class _Impaginatore {
  _Impaginatore(this.r) {
    _nuova();
  }

  final Resoconto r;
  final doc = DocumentoPdf();
  late PaginaPdf p;
  double y = 0;

  void _nuova() {
    p = doc.nuovaPagina();
    y = _margine;
  }

  /// Va a pagina nuova se non ci sono [h] punti liberi.
  void spazio(double h) {
    if (y + h > _fondoPagina) _nuova();
  }

  void titoloSezione(String t, {double dopo = 60}) {
    spazio(36 + dopo);
    y += 26;
    p.testo(_margine, y, t, corpo: 13, grassetto: true);
    y += 6;
    p.linea(_margine, y, _margine + _larghezza, y, ColorePdf.grigioChiaro);
    y += 14;
  }

  void intestazione() {
    p.testo(_margine, y + 18, titoloResoconto(r.da, r.a), corpo: 20, grassetto: true);
    y += 36;
    p.testo(
      _margine,
      y,
      'Dal ${_data(r.da)} al ${_data(r.a)} · ${r.spazio} · creato il ${_data(r.creato)}',
      corpo: 9,
      colore: ColorePdf.grigio,
    );
    y += 20;
  }

  void totali() {
    final t = r.totale;
    final caselle = [
      ('Entrate', t.entrate, _blu),
      ('Spese', t.spese, _arancio),
      ('Messo da parte', t.accantonato, null),
      ('Risultato', t.saldo, null),
    ];
    const gap = 10.0;
    final l = (_larghezza - gap * 3) / 4;
    for (var i = 0; i < caselle.length; i++) {
      final (nome, cent, colore) = caselle[i];
      final x = _margine + i * (l + gap);
      p.rettangolo(x, y, l, 54, ColorePdf.sfondo);
      if (colore != null) p.rettangolo(x + 10, y + 12, 8, 8, colore);
      p.testo(x + (colore == null ? 10 : 22), y + 19, nome, corpo: 9, colore: ColorePdf.grigio);
      p.testo(
        x + 10,
        y + 42,
        accorciaTesto(formattaEuro(cent), l - 20, 14, grassetto: true),
        corpo: 14,
        grassetto: true,
      );
    }
    y += 54 + 18;
    final frase = t.entrate <= 0
        ? (t.uscite > 0 ? 'Nel periodo non ci sono entrate registrate.' : 'Nessun movimento nel periodo.')
        : t.saldo >= 0
            ? 'Ti è rimasto il ${_percento(t.saldo / t.entrate)} di quello che è entrato.'
            : 'Hai speso ${formattaEuro(-t.saldo)} più di quanto è entrato.';
    p.testo(_margine, y, frase, corpo: 10);
    y += 8;
  }

  void meseperMese() {
    if (r.mesi.length < 2) return;
    titoloSezione('Mese per mese', dopo: 200);
    // legenda
    var x = _margine;
    for (final (nome, colore) in [('Entrate', _blu), ('Spese', _arancio)]) {
      p.rettangolo(x, y - 7, 8, 8, colore);
      p.testo(x + 12, y, nome, corpo: 9, colore: ColorePdf.grigio);
      x += 12 + larghezzaTesto(nome, 9) + 16;
    }
    y += 12;
    const altezza = 150.0;
    const asse = 46.0; // spazio per le etichette dell'asse
    final valori = [for (final m in r.totaliPerMese) math.max(m.entrate, m.spese)];
    final massimo = math.max(1, valori.fold(0, math.max));
    final passo = _passoAsse(massimo);
    final cima = (massimo / passo).ceil() * passo;
    final fondo = y + altezza;
    for (var v = 0; v <= cima; v += passo) {
      final yy = fondo - altezza * v / cima;
      p.linea(_margine + asse, yy, _margine + _larghezza, yy, ColorePdf.grigioChiaro);
      p.testo(_margine + asse - 6, yy + 3, _euroTondo(v),
          corpo: 7, colore: ColorePdf.grigio, allinea: AllineamentoPdf.destra);
    }
    final n = r.mesi.length;
    final colonna = (_larghezza - asse) / n;
    final barra = math.min(18.0, (colonna - 8) / 2 - 1);
    final anni = r.mesi.first.year != r.mesi.last.year;
    for (var i = 0; i < n; i++) {
      final m = r.totaliPerMese[i];
      final centro = _margine + asse + colonna * (i + 0.5);
      final he = altezza * m.entrate / cima;
      final hs = altezza * m.spese / cima;
      p.rettangolo(centro - barra - 1, fondo - he, barra, he, _blu);
      p.rettangolo(centro + 1, fondo - hs, barra, hs, _arancio);
      final mese = r.mesi[i];
      final etichetta = Resoconto.meseBreve(mese).split(' ').first;
      p.testo(centro, fondo + 11, anni ? "$etichetta '${mese.year % 100}" : etichetta,
          corpo: 7, colore: ColorePdf.grigio, allinea: AllineamentoPdf.centro);
    }
    p.linea(_margine + asse, fondo, _margine + _larghezza, fondo, ColorePdf.grigio);
    y = fondo + 26;

    // tabella
    final colonne = [_margine + 200, _margine + 300, _margine + 400, _margine + _larghezza];
    void riga(List<String> celle, {bool grassetto = false, ColorePdf colore = ColorePdf.nero}) {
      spazio(16);
      y += 12;
      p.testo(_margine, y, celle[0], corpo: 9, grassetto: grassetto, colore: colore);
      for (var c = 1; c < celle.length; c++) {
        p.testo(colonne[c - 1], y, celle[c],
            corpo: 9, grassetto: grassetto, colore: colore, allinea: AllineamentoPdf.destra);
      }
      y += 4;
    }

    riga(['Mese', 'Entrate', 'Spese', 'Messo da parte', 'Risultato'],
        grassetto: true, colore: ColorePdf.grigio);
    for (var i = 0; i < n; i++) {
      final m = r.totaliPerMese[i];
      riga([
        Resoconto.meseLungo(r.mesi[i]),
        formattaEuro(m.entrate),
        formattaEuro(m.spese),
        formattaEuro(m.accantonato),
        formattaEuro(m.saldo),
      ]);
    }
    p.linea(_margine, y + 2, _margine + _larghezza, y + 2, ColorePdf.grigioChiaro);
    final t = r.totale;
    riga(
      [
        'Totale',
        formattaEuro(t.entrate),
        formattaEuro(t.spese),
        formattaEuro(t.accantonato),
        formattaEuro(t.saldo)
      ],
      grassetto: true,
    );
  }

  /// Righe "nome, barra, importo, percentuale" per categoria.
  void categorie({required bool entrate, required String titolo, int massimo = 10}) {
    final livello = entrate ? 3 : 1;
    final tutte = r.perCategoria(entrate: entrate, livello: livello)
      ..sort((a, b) => b.totale.compareTo(a.totale));
    if (tutte.isEmpty) return;
    final totale = tutte.fold(0, (t, c) => t + c.totale);
    String nome(TotaleCategoria c) => c.percorso.lastWhere((s) => s.isNotEmpty, orElse: () => senzaCategoria);
    final righe = [for (final c in tutte.take(massimo)) (nome(c), c.totale)];
    if (tutte.length > massimo) {
      righe.add(('Altre ${tutte.length - massimo}', tutte.skip(massimo).fold(0, (t, c) => t + c.totale)));
    }
    titoloSezione(titolo);
    final piu = righe.map((e) => e.$2).fold(0, math.max);
    const nomi = 150.0, importi = 80.0, quote = 40.0;
    final spazioBarra = _larghezza - nomi - importi - quote - 16;
    for (final (n, cent) in righe) {
      spazio(20);
      p.testo(_margine, y + 10, accorciaTesto(n, nomi - 8, 9), corpo: 9);
      final l = piu == 0 ? 0.0 : spazioBarra * cent / piu;
      p.rettangolo(_margine + nomi, y + 2, math.max(l, 1), 10, entrate ? _blu : _arancio);
      p.testo(_margine + _larghezza - quote, y + 10, formattaEuro(cent),
          corpo: 9, allinea: AllineamentoPdf.destra);
      p.testo(_margine + _larghezza, y + 10, _percento(totale == 0 ? 0 : cent / totale),
          corpo: 9, colore: ColorePdf.grigio, allinea: AllineamentoPdf.destra);
      y += 17;
    }
  }

  void speseGrandi({int quante = 10}) {
    final spese = [
      for (final x in r.righe)
        if (x.eSpesa && x.importoCent < 0) x,
    ]..sort((a, b) => a.importoCent.compareTo(b.importoCent));
    if (spese.isEmpty) return;
    titoloSezione('Le spese più grandi');
    const data = 62.0, importo = 80.0, categoria = 150.0;
    final descrizione = _larghezza - data - importo - categoria - 12;
    for (final s in spese.take(quante)) {
      spazio(18);
      y += 12;
      p.testo(_margine, y, _data(s.data), corpo: 9, colore: ColorePdf.grigio);
      p.testo(
        _margine + data,
        y,
        accorciaTesto(s.descrizione.isEmpty ? '(senza descrizione)' : s.descrizione, descrizione - 8, 9),
        corpo: 9,
      );
      final cat = s.categoria.isEmpty ? senzaCategoria : s.categoria.last;
      p.testo(_margine + data + descrizione, y, accorciaTesto(cat, categoria - 8, 9),
          corpo: 9, colore: ColorePdf.grigio);
      p.testo(_margine + _larghezza, y, formattaEuro(-s.importoCent),
          corpo: 9, allinea: AllineamentoPdf.destra);
      y += 5;
    }
  }

  void piePagina() {
    final n = doc.pagine.length;
    for (var i = 0; i < n; i++) {
      final pg = doc.pagine[i];
      final yy = PaginaPdf.altezza - 32;
      pg.linea(_margine, yy - 12, _margine + _larghezza, yy - 12, ColorePdf.grigioChiaro);
      pg.testo(_margine, yy, 'Gestione Fondi · ${r.spazio}', corpo: 8, colore: ColorePdf.grigio);
      pg.testo(_margine + _larghezza, yy, 'Pagina ${i + 1} di $n',
          corpo: 8, colore: ColorePdf.grigio, allinea: AllineamentoPdf.destra);
    }
  }
}

/// Passo "rotondo" per l'asse (1, 2 o 5 per una potenza di 10) con 3-5 linee.
int _passoAsse(int massimo) {
  final grezzo = massimo / 4;
  var potenza = 1;
  while (potenza * 10 <= grezzo) {
    potenza *= 10;
  }
  for (final f in [1, 2, 5, 10]) {
    if (potenza * f >= grezzo) return math.max(potenza * f, 100);
  }
  return potenza * 10;
}

/// Il PDF del resoconto. [comprimi] = zlib (con intestazione), facoltativo.
Uint8List creaResocontoPdf(Resoconto r, {List<int> Function(List<int>)? comprimi}) {
  final i = _Impaginatore(r)
    ..intestazione()
    ..totali()
    ..meseperMese()
    ..categorie(entrate: false, titolo: 'Dove sono andati i soldi')
    ..speseGrandi()
    ..categorie(entrate: true, titolo: 'Da dove sono arrivati', massimo: 8)
    ..piePagina();
  return i.doc
      .salva(titolo: '${titoloResoconto(r.da, r.a)} - ${r.spazio}', creato: r.creato, comprimi: comprimi);
}
