// Banco di prova dei test del telefono (diviso in tre file, che girano in
// parallelo): apre le aree principali e le pagine piu' usate su uno schermo
// da 360x780 punti e controlla che niente esca dai bordi (overflow), anche
// col testo grande (130%), e che ogni cosa toccabile abbia un nome per lo
// screen reader, misuri almeno 48 punti e che i testi abbiano contrasto a
// sufficienza (linee guida WCAG). Con la variabile d'ambiente
// SCHERMATE=<cartella> salva anche un PNG per ogni schermata, per guardarle:
//
//   SCHERMATE=/tmp/schermate TZ=Europe/Rome flutter test test/telefono_*_test.dart
//
// I dati sono inventati e creati qui, non vengono da nessuna banca.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:gestione_fondi/comune/moduli.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:gestione_fondi/dati/piani.dart';
import 'package:gestione_fondi/dati/schema.dart';
import 'package:gestione_fondi/dati/servizi.dart';
import 'package:gestione_fondi/dati/sincronizzazione.dart';
import 'package:gestione_fondi/guscio.dart';
import 'package:gestione_fondi/main.dart';
import 'package:gestione_fondi/schermate/analisi.dart';
import 'package:gestione_fondi/schermate/piani.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart' hide Column;
import 'package:supabase_flutter/supabase_flutter.dart' show AuthClientOptions, SupabaseClient;

import 'caratteri.dart';

const _utente = '11111111-1111-1111-1111-111111111111';
const _personale = '99999999-0000-0000-0000-000000000001';
const _schermo = Key('schermo-telefono');

/// Un telefono comune, in punti logici.
const _telefono = Size(360, 780);

/// Cartella dove salvare le schermate (variabile d'ambiente SCHERMATE), o null.
final cartellaSchermate = Platform.environment['SCHERMATE'];
late Directory _cartella;
late PowerSyncDatabase _db;

/// Da chiamare all'inizio di main(): caratteri veri e database nuovo per ogni test.
void preparaTelefono() {
  setUpAll(() async {
    await initializeDateFormatting('it_IT');
    await caricaCaratteriDiProva();
  });

  setUp(() async {
    _cartella = await Directory.systemTemp.createTemp('telefono_test');
    _db = PowerSyncDatabase(schema: schema, path: '${_cartella.path}/prova.db');
    await _db.initialize();
  });

  tearDown(() => _cartella.delete(recursive: true));
}

Widget _app({Widget home = const Guscio()}) {
  final client = SupabaseClient(
    'http://localhost:54321',
    'chiave-di-prova',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  final archivio = Archivio(_db, utenteId: () => _utente);
  return RepaintBoundary(
    key: _schermo,
    child: Servizi(
      archivio: archivio,
      sinc: Sincronizzazione(_db, client),
      child: GestioneFondiApp(home: home),
    ),
  );
}

/// Avvia l'app sul telefono e aspetta il cruscotto.
Future<void> avvia(WidgetTester tester, {double testo = 1}) async {
  await tester.runAsync(() => _semina(_db, DateTime.now()));
  tester.view.physicalSize = _telefono;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (testo != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = testo;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await tester.pumpWidget(_app());
  await _aspetta(tester, find.text('Saldo disponibile'));
}

Future<void> fine(WidgetTester tester, Fotografo foto, String cosa) async {
  await _chiudi(tester);
  foto.raccogli('fine');
  expect(foto.problemi, isEmpty, reason: '$cosa:\n${foto.problemi.join('\n')}');
}

/// Le cinque aree della barra in basso e tutte le loro schede.
Future<void> giroAree(WidgetTester tester, Fotografo foto) async {
  await foto.scatta('01-cruscotto');
  await foto.intera('01-cruscotto-intera');

  await tester.tap(find.text('Movimenti').first);
  await _aspetta(tester, find.text('Farmacia'));
  await foto.scatta('02-movimenti');
  await foto.intera('02-movimenti-intera');

  await tester.tap(find.text('Pianifica').first);
  await _aspetta(tester, find.text('Scadenze'));
  final schedePiani = find.descendant(of: find.byType(Piani), matching: find.byType(TabBarView));
  for (final (i, nome) in _schedePianifica.indexed) {
    if (i > 0) {
      DefaultTabController.of(tester.element(schedePiani)).animateTo(i);
      await _attendi(tester);
    }
    await foto.scatta('03-pianifica-$i-${_nomeFile(nome)}');
    await foto.intera('03-pianifica-$i-${_nomeFile(nome)}-intera');
    final viste = _vistePianifica[nome] ?? const <String>[];
    for (final vista in viste) {
      await tester.tap(find.descendant(of: find.byType(Piani), matching: find.text(vista)).first);
      await _attendi(tester);
      // l'ultima vista e' quella di partenza: gia' fotografata
      if (vista == viste.last) continue;
      await foto.scatta('03-pianifica-$i-${_nomeFile(nome)}-${_nomeFile(vista)}');
      await foto.intera('03-pianifica-$i-${_nomeFile(nome)}-${_nomeFile(vista)}-intera');
    }
  }

  await tester.tap(find.text('Analisi').first);
  await _aspetta(tester, find.text('Questo mese'));
  final schedeAnalisi = find.descendant(of: find.byType(Analisi), matching: find.byType(TabBarView));
  for (final (i, nome) in _schedeAnalisi.indexed) {
    if (i > 0) {
      DefaultTabController.of(tester.element(schedeAnalisi)).animateTo(i);
      await _attendi(tester);
    }
    await foto.scatta('04-analisi-$i-${_nomeFile(nome)}');
    await foto.intera('04-analisi-$i-${_nomeFile(nome)}-intera');
  }

  await tester.tap(find.text('Profilo').first);
  await _aspetta(tester, find.text('Coppia e spazi'));
  await foto.scatta('05-profilo');
  await foto.intera('05-profilo-intera');
}

/// Le pagine che si aprono dal cruscotto, dai movimenti e dalle scadenze.
Future<void> giroPagine(WidgetTester tester, Fotografo foto) async {
  // si parte dal cruscotto, anche dopo il giro delle aree
  await tester.tap(find.text('Cruscotto').first);
  await _aspetta(tester, find.text('Saldo disponibile'));
  NavigatorState navigatore() => tester.state<NavigatorState>(find.byType(Navigator).first);

  /// Aspetta che la pagina appena chiusa sia uscita del tutto: finche' scorre via
  /// e' ancora nell'albero, e il primo elenco trovato sarebbe il suo.
  Future<void> ferma() async {
    for (var i = 0; i < 20; i++) {
      final elenchi = find.byType(Scrollable);
      if (elenchi.evaluate().isEmpty || (ModalRoute.of(tester.element(elenchi.first))?.isCurrent ?? true)) return;
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Apre una pagina toccando [apri], la fotografa e torna indietro.
  /// Se [apri] non si trova (una ListView costruisce solo quello che si vede),
  /// riparte dall'inizio della pagina e scorre finche' non compare.
  /// Con [poi] tocca anche una voce della pagina aperta (es. "Spesa" nel foglio
  /// "Aggiungi"); con [dentro] fa altre pagine prima di tornare indietro.
  Future<void> pagina(String nome, Finder apri, {Finder? attesa, Finder? poi, Future<void> Function()? dentro}) async {
    // la pagina sotto puo' essere ancora in caricamento (sotto carico): fino a tre tentativi
    for (var tentativo = 0; tentativo < 3 && !_trovato(apri); tentativo++) {
      if (tentativo > 0) await _caricato(tester);
      final elenco = find.byType(Scrollable).first;
      await tester.drag(elenco, const Offset(0, 4000));
      await _attendi(tester);
      // scrollUntilVisible non va: con i finder ".first" lancia subito se la riga
      // non e' ancora costruita. Si scorre a mano, finche' compare o si arriva in fondo.
      final posizione = tester.state<ScrollableState>(elenco).position;
      while (!_trovato(apri) && posizione.pixels < posizione.maxScrollExtent) {
        await tester.drag(elenco, const Offset(0, -300));
        await tester.pump();
      }
      // trovata al margine di quello che l'elenco ha costruito: si porta in vista
      // subito, prima che un modulo sopra finisca di caricare e la spinga fuori
      if (_trovato(apri)) await tester.ensureVisible(apri);
      await _attendi(tester);
    }
    if (!_trovato(apri)) {
      foto.problemi.add('$nome: non trovato da dove aprirla');
      return;
    }
    await tester.ensureVisible(apri);
    await tester.pump();
    await tester.tap(apri, warnIfMissed: false);
    // la transizione tra pagine dura fino a 800 ms: finita quella, la pagina e' opaca
    await tester.pump(const Duration(milliseconds: 900));
    await _attendi(tester);
    if (poi != null) {
      if (!_trovato(poi)) {
        foto.problemi.add('$nome: non trovato dove toccare dopo l\'apertura');
        navigatore().pop();
        await _attendi(tester);
        return;
      }
      await tester.tap(poi, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 900));
      await _attendi(tester);
    }
    // aspetta il contenuto della pagina, se compare: col testo grande puo' stare
    // piu' in basso, in una lista che costruisce solo quello che si vede
    if (attesa != null) await _aspetta(tester, attesa, obbligatorio: false);
    await foto.scatta('10-$nome');
    await foto.intera('10-$nome-intera');
    if (dentro != null) await dentro();
    navigatore().pop();
    await ferma();
    await _attendi(tester);
  }

  Finder scorciatoia(String nome) => find.descendant(of: find.byType(GrigliaScorciatoie), matching: find.text(nome));
  // i quattro preferiti di partenza stanno nel cruscotto, gli altri in "Tutti gli strumenti"
  await pagina('patrimonio', scorciatoia('Patrimonio'));
  await pagina('salute', scorciatoia('Salute'));
  await pagina('e-se', scorciatoia('E se…'));
  await pagina('coppia', scorciatoia('Coppia'));
  await pagina(
    'strumenti',
    scorciatoia('Tutti gli strumenti'),
    attesa: find.text('Simulazioni'),
    dentro: () async {
      for (final (file, nome) in [
        ('spese-730', 'Spese 730'),
        ('isee-e-bollo', 'ISEE e bollo'),
        ('garanzie', 'Garanzie'),
        ('amici', 'Amici'),
      ]) {
        await pagina(file, find.text(nome).first);
      }
    },
  );
  await pagina('personalizza', find.text('Personalizza il cruscotto').first, attesa: find.text('Patrimonio'));
  await pagina('anno-in-breve', find.textContaining('in breve').first);
  await pagina('conto-deposito', find.text('Deposito Revolut').first, attesa: find.textContaining('anni'));
  await pagina('salvadanaio', find.text('Salvadanaio viaggio').first);

  // dal cruscotto: quanto posso spendere, previsione, piano di risparmio
  for (final (nome, testo) in [
    ('spendibile', 'Quanto posso spendere'),
    ('previsione', 'Previsione'),
    ('piano-di-risparmio', 'Piano di risparmio'),
  ]) {
    final f = find.textContaining(testo);
    if (f.evaluate().isNotEmpty) await pagina(nome, f.first);
  }

  // movimenti: dettaglio di una spesa e nuovo movimento
  await tester.tap(find.text('Movimenti').first);
  await _aspetta(tester, find.text('Farmacia'));
  await pagina('dettaglio-movimento', find.text('Farmacia').first, attesa: find.textContaining('18,50'));
  await pagina('aggiungi', find.byType(FloatingActionButton).first, attesa: find.text('Scadenza'));
  await pagina(
    'nuovo-movimento',
    find.byType(FloatingActionButton).first,
    poi: find.descendant(of: find.byType(BottomSheet), matching: find.text('Spesa')),
    attesa: find.text('Importo'),
  );

  // scadenze: l'editor
  await tester.tap(find.text('Pianifica').first);
  await _aspetta(tester, find.text('Scadenze'));
  await pagina('nuova-scadenza', find.byType(FloatingActionButton).first, attesa: find.text('Salva'));

  // profilo: la pagina Account (password, uscita, eliminazione in fondo)
  await tester.tap(find.text('Profilo').first);
  await _aspetta(tester, find.text('Coppia e spazi'));
  await pagina('account', find.byIcon(Icons.chevron_right).first, attesa: find.text('Elimina account'));
}

const _schedePianifica = ['Scadenze', 'Budget', 'Risparmi', 'Viaggi'];

/// Dentro alcune schede di Pianifica c'e' una scelta in alto: si fotografa ogni vista.
const _vistePianifica = {
  'Scadenze': ['Calendario', 'Elenco'],
  'Risparmi': ['Obiettivi', 'Da parte', 'Piano'],
};
const _schedeAnalisi = ['Mese', 'Anno', 'Flusso dei soldi', 'Calendario'];

String _nomeFile(String nome) =>
    nome.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');

/// Se [f] trova qualcosa (anche per i finder con `.first`, che altrimenti lanciano).
bool _trovato(Finder f) {
  try {
    return f.evaluate().isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Lascia lavorare il database (che gira fuori dal tempo finto dei test) e
/// ridisegna: al massimo 10 giri da 50 ms (veri e finti), come prima, ma si
/// ferma dopo tre giri di fila senza niente da disegnare. Prima i 10 giri
/// erano sempre tutti: quasi tutto il tempo del test se ne andava ad
/// aspettare uno schermo gia' fermo.
Future<void> _attendi(WidgetTester tester) async {
  var fermi = 0;
  for (var i = 0; i < 10 && fermi < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
    fermi = tester.binding.hasScheduledFrame ? 0 : fermi + 1;
  }
}

/// Le attese sotto contano il tempo vero, non i giri: [_attendi] ora finisce
/// presto quando lo schermo e' fermo, ma il database puo' essere lento (CI).
bool _entro(Stopwatch s, int secondi) => s.elapsed < Duration(seconds: secondi);

/// Aspetta che spariscano le rotelle di caricamento (al massimo qualche secondo).
Future<void> _caricato(WidgetTester tester) async {
  // solo le rotelle e le barre senza valore: quelle con un valore (garanzie,
  // obiettivi, budget) restano sullo schermo e non vogliono dire "sto caricando"
  bool caricando() => find.byWidgetPredicate((w) => w is ProgressIndicator && w.value == null).evaluate().isNotEmpty;
  final orologio = Stopwatch()..start();
  while (caricando() && _entro(orologio, 12)) {
    await _attendi(tester);
  }
}

/// Aspetta che compaia [f] (e lo esige, se [obbligatorio]).
Future<void> _aspetta(WidgetTester tester, Finder f, {bool obbligatorio = true}) async {
  await tester.pump();
  final orologio = Stopwatch()..start();
  while (!_trovato(f) && _entro(orologio, 15)) {
    await _attendi(tester);
  }
  if (obbligatorio) expect(f, findsWidgets);
}

/// Smonta le schermate, cosi' le letture in ascolto sul database si chiudono.
Future<void> _chiudi(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _attendi(tester);
}

/// Raccoglie gli errori di disegno (overflow e simili) e, se e' stata data una
/// cartella, salva un PNG di quello che si vede.
class Fotografo {
  Fotografo(this.tester, this.cartella, {this.controlli = false});
  final WidgetTester tester;
  final String? cartella;

  /// Applica le linee guida di accessibilita' di Flutter a ogni schermata
  /// (serve `tester.ensureSemantics()`).
  final bool controlli;
  final problemi = <String>[];

  static final _regole = <(String, AccessibilityGuideline)>[
    ('bersagli da 48 punti', androidTapTargetGuideline),
    ('nomi per lo screen reader', labeledTapTargetGuideline),
  ];

  Future<void> scatta(String nome) async {
    await _caricato(tester);
    raccogli(nome);
    if (controlli) {
      for (final (regola, guida) in _regole) {
        final esito = await guida.evaluate(tester);
        if (!esito.passed) problemi.add('$nome, $regola: ${esito.reason}');
      }
      for (final p in await _contrastoTesti(tester)) {
        problemi.add('$nome, contrasto dei testi: $p');
      }
    }
    if (cartella == null) return;
    await tester.runAsync(() async {
      final limite = tester.renderObject<RenderRepaintBoundary>(find.byKey(_schermo));
      final immagine = await limite.toImage(pixelRatio: 2);
      final png = await immagine.toByteData(format: ui.ImageByteFormat.png);
      File('$cartella/$nome.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  /// Allunga lo schermo per vedere la pagina per intero, poi torna al telefono.
  Future<void> intera(String nome) async {
    tester.view.physicalSize = Size(_telefono.width, 2800);
    await tester.pump();
    await _attendi(tester);
    await scatta(nome);
    tester.view.physicalSize = _telefono;
    await tester.pump();
    await _attendi(tester);
  }

  void raccogli(String nome) {
    for (var e = tester.takeException(); e != null; e = tester.takeException()) {
      problemi.add('$nome: ${'$e'.trim().split('\n').first}');
    }
  }
}

/// Contrasto dei testi secondo le WCAG: 4,5 per il testo normale, 3 per quello
/// grande (da 18 punti, o da 14 in grassetto). Il colore del testo e' quello
/// dello stile; lo sfondo si legge dai pixel subito fuori dalla scritta, cosi'
/// l'antialiasing delle lettere piccole non confonde la misura (il controllo
/// di Flutter, che guarda i pixel delle lettere, sbaglia spesso a 1x).
Future<List<String>> _contrastoTesti(WidgetTester tester) async {
  final limite = tester.renderObject<RenderRepaintBoundary>(find.byKey(_schermo));
  final (ui.Image immagine, ByteData dati) = (await tester.runAsync(() async {
    final i = await limite.toImage(pixelRatio: 1);
    return (i, (await i.toByteData())!);
  }))!;
  final larghezza = immagine.width;
  final altezza = immagine.height;
  immagine.dispose();
  Color pixel(int x, int y) {
    final o = (y * larghezza + x) * 4;
    return Color.fromARGB(255, dati.getUint8(o), dati.getUint8(o + 1), dati.getUint8(o + 2));
  }

  String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
  double contrasto(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  // sotto al bottone "+" il testo e' coperto: non e' un problema di contrasto
  final bottoni = <Rect>[
    for (final e in find.byType(FloatingActionButton).evaluate())
      if (e.renderObject case final RenderBox b when b.hasSize)
        MatrixUtils.transformRect(b.getTransformTo(limite), Offset.zero & b.size),
  ];
  final problemi = <String>[];
  final visti = <String>{};
  for (final el in find.byType(RichText).evaluate()) {
    final ro = el.renderObject;
    if (ro is! RenderParagraph || !ro.attached || !ro.hasSize) continue;
    // pagine sotto a quella aperta, schede non visibili: non si vedono
    var nascosto = false;
    el.visitAncestorElements((a) {
      final w = a.widget;
      if (w is Offstage && w.offstage) nascosto = true;
      return !nascosto;
    });
    if (nascosto) continue;
    final testo = ro.text.toPlainText().trim();
    if (testo.isEmpty) continue;
    // le icone sono un carattere dell'area privata di Unicode: non sono testo
    if (ro.text.style?.fontFamily == 'MaterialIcons' || (testo.runes.length == 1 && testo.runes.first >= 0xE000)) {
      continue;
    }
    // sotto a un foglio o a un dialogo la pagina e' velata: non si legge comunque
    if (ModalRoute.of(el)?.isCurrent == false) continue;
    final r = MatrixUtils.transformRect(ro.getTransformTo(limite), Offset.zero & ro.size);
    if (!r.isFinite || r.left < 2 || r.top < 2 || r.right > larghezza - 2 || r.bottom > altezza - 2) continue;
    if (bottoni.any((b) => b.overlaps(r))) continue;
    // sfondo: 2 px fuori dal rettangolo del testo, agli angoli e a meta' dei lati
    final l = r.left.floor() - 2, t = r.top.floor() - 2, d = r.right.ceil() + 1, b = r.bottom.ceil() + 1;
    final cx = ((l + d) / 2).round(), cy = ((t + b) / 2).round();
    final conteggi = <Color, int>{};
    for (final (x, y) in [(l, t), (cx, t), (d, t), (l, cy), (d, cy), (l, b), (cx, b), (d, b)]) {
      conteggi.update(pixel(x, y), (n) => n + 1, ifAbsent: () => 1);
    }
    final piuFrequente = (conteggi.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first;
    // sfondo incerto (sfumatura, bordo di un altro elemento): non si giudica
    if (piuFrequente.value < 5) continue;
    final sfondo = piuFrequente.key;
    bool vicino(Color a, Color b) => ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs()) * 255 < 70;
    bool visibile(Color c) {
      for (var y = r.top.floor(); y < r.bottom.ceil(); y++) {
        for (var x = r.left.floor(); x < r.right.ceil(); x++) {
          if (vicino(pixel(x, y), c)) return true;
        }
      }
      return false;
    }

    // ogni colore usato nel testo (lo stile principale e quelli dei pezzi colorati)
    final stili = <TextStyle>[?ro.text.style];
    ro.text.visitChildren((span) {
      if (span.style?.color != null) stili.add(span.style!);
      return true;
    });
    for (final stile in stili) {
      final colore = stile.color;
      if (colore == null) continue;
      // testo disattivato (38% di opacita'): le WCAG non lo contano
      if (colore.a <= 0.45) continue;
      final davanti = Color.alphaBlend(colore, sfondo);
      // se il colore del testo non compare nei pixel, il testo e' coperto da altro (es. il bottone +)
      if (!visibile(davanti)) continue;
      final dimensione = stile.fontSize ?? ro.text.style?.fontSize ?? 14;
      final grassetto = (stile.fontWeight ?? ro.text.style?.fontWeight ?? FontWeight.w400).value >= 700;
      final minimo = dimensione >= 18 || (grassetto && dimensione >= 14) ? 3.0 : 4.5;
      final rapporto = contrasto(davanti, sfondo);
      final chiave = '$testo|${hex(davanti)}|${hex(sfondo)}';
      if (rapporto < minimo - 0.05 && visti.add(chiave)) {
        problemi.add(
          '"${testo.length > 40 ? '${testo.substring(0, 40)}…' : testo}" (${dimensione.toStringAsFixed(0)} px) '
          '${hex(davanti)} su ${hex(sfondo)}: ${rapporto.toStringAsFixed(2)} < $minimo',
        );
      }
    }
  }
  return problemi;
}

/// Le categorie vere (dal seed di Supabase), se il file c'e'; altrimenti poche a mano.
Future<void> _caricaCategorie(PowerSyncDatabase db) async {
  final file = File('../supabase/seed/categorie.sql');
  if (file.existsSync()) {
    // solo l'INSERT: il resto del file (on conflict, blocco do $$) e' per Postgres
    final testo = file.readAsStringSync();
    final da = testo.indexOf('insert into public.categories');
    final a = testo.indexOf('\non conflict', da);
    if (da >= 0) {
      final sql = testo
          .substring(da, a > da ? a : testo.length)
          .replaceFirst('insert into public.categories', 'INSERT INTO categories')
          .replaceAll(RegExp(r'\btrue\b'), '1')
          .replaceAll(RegExp(r'\bfalse\b'), '0');
      await db.execute(sql);
      return;
    }
  }
  for (final (chiave, parent, livello, tipo, nome) in [
    ('spesa.casa', null, 1, 'spesa', 'Casa'),
    ('spesa.casa.abitazione', 'spesa.casa', 2, 'spesa', 'Abitazione'),
    ('spesa.casa.abitazione.affitto', 'spesa.casa.abitazione', 3, 'spesa', 'Affitto'),
    ('spesa.alimentari', null, 1, 'spesa', 'Alimentari'),
    ('spesa.alimentari.spesa', 'spesa.alimentari', 2, 'spesa', 'Spesa'),
    ('spesa.alimentari.spesa.supermercato', 'spesa.alimentari.spesa', 3, 'spesa', 'Supermercato'),
    ('entrata.lavoro', null, 1, 'entrata', 'Lavoro'),
    ('entrata.lavoro.stipendio', 'entrata.lavoro', 2, 'entrata', 'Stipendio'),
  ]) {
    await db.execute('INSERT INTO categories (id, parent_id, livello, tipo, nome, chiave) VALUES (?, ?, ?, ?, ?, ?)', [
      idCategoria(chiave),
      parent == null ? null : idCategoria(parent),
      livello,
      tipo,
      nome,
      chiave,
    ]);
  }
}

/// Otto mesi di una famiglia inventata: stipendio, affitto, spesa, bollette,
/// abbonamenti, un deposito e un salvadanaio, il conto cointestato, le
/// scadenze e due obiettivi.
Future<void> _semina(PowerSyncDatabase db, DateTime oggi) async {
  final archivio = Archivio(db, utenteId: () => _utente);
  await db.execute("INSERT INTO spaces (id, nome, tipo, owner_id) VALUES (?, 'Personale', 'personale', ?)", [
    _personale,
    _utente,
  ]);
  await _caricaCategorie(db);
  final coppia = await archivio.creaSpazioCondiviso('Coppia');
  final inizio = DateTime(oggi.year, oggi.month - 7, 1);

  Future<String> conto(String spazio, String nome, String tipo, int saldo, {String? istituto, String? padre}) =>
      archivio.creaConto(
        spaceId: spazio,
        nome: nome,
        tipo: tipo,
        istituto: istituto,
        saldoInizialeCent: saldo,
        dataSaldoIniziale: inizio,
        contoPadreId: padre,
      );
  // saldi di partenza che reggono otto mesi di spese: nelle schermate i conti restano in positivo
  final revolut = await conto(_personale, 'Revolut', 'corrente', 485000, istituto: 'Revolut');
  final contanti = await conto(_personale, 'Contanti', 'contanti', 30000);
  final deposito = await conto(
    _personale,
    'Deposito Revolut',
    'risparmio',
    240000,
    istituto: 'Revolut',
    padre: revolut,
  );
  final salvadanaio = await conto(
    _personale,
    'Salvadanaio viaggio',
    'salvadanaio',
    42000,
    istituto: 'Revolut',
    padre: revolut,
  );
  final comune = await conto(coppia, 'Cointestato', 'corrente', 73000, istituto: 'Revolut');

  Future<String?> cat(String chiave) async {
    final r = await db.getOptional(
      'SELECT id FROM categories WHERE chiave = ? OR chiave LIKE ? ORDER BY livello DESC LIMIT 1',
      [chiave, '%$chiave%'],
    );
    return r?['id'] as String?;
  }

  final stipendio = await cat('entrata.lavoro.stipendio');
  final affitto = await cat('spesa.casa.abitazione.affitto');
  final luce = await cat('energia_elettrica');
  final gas = await cat('utenze.gas');
  final internet = await cat('internet_casa');
  final supermercato = await cat('supermercato');
  final ristorante = await cat('ristorante');
  final carburante = await cat('carburante');
  final farmacia = await cat('farmacia');
  final palestra = await cat('palestra');
  final streaming = await cat('streaming');
  final abbigliamento = await cat('abbigliamento');

  Future<void> movimento(
    String conto,
    DateTime data,
    int cent,
    String descrizione,
    String? categoria, {
    bool entrata = false,
  }) async {
    if (data.isAfter(oggi)) return;
    await archivio.creaMovimento(
      accountId: conto,
      entrata: entrata,
      importoCent: cent,
      data: data,
      descrizione: descrizione,
      categoryId: categoria,
    );
  }

  Future<void> giro(String da, String a, DateTime data, int cent, String descrizione) async {
    if (data.isAfter(oggi)) return;
    await archivio.creaTrasferimento(
      daContoId: da,
      aContoId: a,
      importoCent: cent,
      data: data,
      descrizione: descrizione,
    );
  }

  for (var i = 7; i >= 0; i--) {
    final m = DateTime(oggi.year, oggi.month - i, 1);
    DateTime d(int giorno) => DateTime(m.year, m.month, giorno);
    final v = m.month; // variazione da mese a mese
    await movimento(revolut, d(27), 165000, 'Stipendio', stipendio, entrata: true);
    await movimento(revolut, d(1), 65000, 'Affitto', affitto);
    for (final g in [4, 11, 18, 25]) {
      await movimento(revolut, d(g), 6800 + (g * 37 + v * 53) % 2500, 'Supermercato', supermercato);
    }
    await movimento(revolut, d(5), 2790, 'Internet casa', internet);
    await movimento(revolut, d(15), 1299, 'Streaming video', streaming);
    await movimento(revolut, d(3), 3500, 'Palestra', palestra);
    if (v.isEven) await movimento(revolut, d(12), 6400 + (v * 311) % 2000, 'Bolletta della luce', luce);
    await movimento(revolut, d(8), 6000, 'Carburante', carburante);
    await movimento(revolut, d(22), 5500, 'Carburante', carburante);
    await movimento(revolut, d(20), 4200 + (v * 173) % 1800, 'Pizzeria', ristorante);
    await movimento(contanti, d(9), 1850, 'Farmacia', farmacia);
    await movimento(contanti, d(16), 1200, 'Caffè e cornetti', null);
    if (i == 2) await movimento(revolut, d(14), 8900, 'Abbigliamento', abbigliamento);
    if (i == 4) await movimento(revolut, d(10), 4000, 'Rimborso spese', null, entrata: true);
    await giro(revolut, deposito, d(28), 20000, 'Al deposito');
    await giro(revolut, salvadanaio, d(28), 5000, 'Per il viaggio');
    await giro(revolut, comune, d(2), 30000, 'Quota spese di casa');
    await movimento(comune, d(6), 11000 + (v * 97) % 3000, 'Spesa settimanale', supermercato);
    await movimento(comune, d(19), 9800, 'Spesa settimanale', supermercato);
    if (v.isOdd) await movimento(comune, d(13), 8700, 'Bolletta del gas', gas);
    await movimento(comune, d(24), 5600, 'Cena fuori', ristorante);
  }

  Future<void> scadenza(
    String tipo,
    String nome,
    int cent,
    Frequenza frequenza,
    DateTime inizio, {
    String? conto,
    String? categoria,
    bool stimato = false,
    String? spazio,
  }) => archivio.scadenze.salva(
    spaceId: spazio ?? _personale,
    tipo: tipo,
    nome: nome,
    // le uscite hanno l'importo negativo, come le salva l'editor
    importoCent: -cent,
    importoStimato: stimato,
    frequenza: frequenza,
    inizio: inizio,
    accountId: conto,
    categoryId: categoria,
  );
  await scadenza('affitto', 'Affitto', 65000, Frequenza.mensile, inizio, conto: revolut, categoria: affitto);
  await scadenza(
    'abbonamento',
    'Internet casa',
    2790,
    Frequenza.mensile,
    DateTime(inizio.year, inizio.month, 5),
    conto: revolut,
    categoria: internet,
  );
  await scadenza(
    'abbonamento',
    'Streaming video',
    1299,
    Frequenza.mensile,
    DateTime(inizio.year, inizio.month, 15),
    conto: revolut,
    categoria: streaming,
  );
  await scadenza(
    'abbonamento',
    'Palestra',
    3500,
    Frequenza.mensile,
    DateTime(inizio.year, inizio.month, 3),
    conto: revolut,
    categoria: palestra,
  );
  await scadenza(
    'bolletta',
    'Luce',
    7000,
    Frequenza.bimestrale,
    DateTime(inizio.year, inizio.month + 1, 12),
    conto: revolut,
    categoria: luce,
    stimato: true,
  );
  await scadenza(
    'assicurazione',
    'Assicurazione auto',
    42000,
    Frequenza.annuale,
    DateTime(oggi.year - 1, oggi.month + 2, 10),
    conto: revolut,
  );
  await scadenza(
    'bolletta',
    'Gas',
    8700,
    Frequenza.bimestrale,
    DateTime(inizio.year, inizio.month, 13),
    conto: comune,
    categoria: gas,
    stimato: true,
    spazio: coppia,
  );

  final piani = ArchivioPiani(archivio);
  await piani.salvaObiettivo(spaceId: _personale, nome: 'Fondo emergenze', importoCent: 600000, accountId: deposito);
  await piani.salvaObiettivo(
    spaceId: _personale,
    nome: 'Viaggio in Portogallo',
    importoCent: 180000,
    scadenza: DateTime(oggi.year + 1, 6, 1),
    accountId: salvadanaio,
  );
}
