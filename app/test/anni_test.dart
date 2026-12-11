// Test di carico con anni di movimenti: 2, 5 e 10 anni di una famiglia
// INVENTATA su tutti i settori del catalogo (vedi aiuti/generatore_anni.dart).
// Per ogni durata misura quanto ci mettono i calcoli pesanti e le schermate,
// controlla che i conti tornino (saldi, totali dell'anno), che il
// riconoscimento automatico trovi le scadenze di ogni settore e che nessuna
// schermata vada in errore, anche sul telefono.
//
// Tutto vive in un database SQLite temporaneo che viene cancellato alla fine
// di ogni test: nessun movimento finisce nell'app vera o su Supabase.
//
// Alla fine stampa una tabella con i tempi; con RAPPORTO_ANNI=<file> la salva:
//
//   ANNI_COMPLETI=1 RAPPORTO_ANNI=/tmp/rapporto_anni.md TZ=Europe/Rome flutter test test/anni_test.dart
//
// Senza ANNI_COMPLETI gira solo il test a 2 anni (circa 2 minuti), come guardia nella CI.
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Column;
import 'package:flutter_test/flutter_test.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:gestione_fondi/dati/abbonamenti.dart';
import 'package:gestione_fondi/dati/analisi.dart';
import 'package:gestione_fondi/dati/anno_in_breve.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:gestione_fondi/dati/backup.dart';
import 'package:gestione_fondi/dati/flusso.dart';
import 'package:gestione_fondi/dati/resoconto.dart';
import 'package:gestione_fondi/dati/schema.dart';
import 'package:gestione_fondi/dati/servizi.dart';
import 'package:gestione_fondi/dati/sincronizzazione.dart';
import 'package:gestione_fondi/guscio.dart';
import 'package:gestione_fondi/main.dart';
import 'package:gestione_fondi/schermate/abbonamenti.dart';
import 'package:gestione_fondi/schermate/amici.dart';
import 'package:gestione_fondi/schermate/analisi.dart';
import 'package:gestione_fondi/schermate/anno_in_breve.dart';
import 'package:gestione_fondi/schermate/calendario.dart';
import 'package:gestione_fondi/schermate/consigli.dart';
import 'package:gestione_fondi/schermate/contanti.dart';
import 'package:gestione_fondi/schermate/conto_deposito.dart';
import 'package:gestione_fondi/schermate/coppia.dart';
import 'package:gestione_fondi/schermate/esporta.dart';
import 'package:gestione_fondi/schermate/garanzie.dart';
import 'package:gestione_fondi/schermate/movimenti.dart';
import 'package:gestione_fondi/schermate/giacenze.dart';
import 'package:gestione_fondi/schermate/patrimonio.dart';
import 'package:gestione_fondi/schermate/piani.dart';
import 'package:gestione_fondi/schermate/piano_risparmio.dart';
import 'package:gestione_fondi/schermate/previsione.dart';
import 'package:gestione_fondi/schermate/rate.dart';
import 'package:gestione_fondi/schermate/salute.dart';
import 'package:gestione_fondi/schermate/simulatore.dart';
import 'package:gestione_fondi/schermate/spendibile.dart';
import 'package:gestione_fondi/schermate/viaggi.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthClientOptions, SupabaseClient;

import 'aiuti/caratteri.dart';
import 'aiuti/generatore_anni.dart';

const _durate = [2, 5, 10];

/// Oltre questo un calcolo e' un problema da correggere, non solo da annotare.
const _limiteCalcolo = Duration(seconds: 15);
const _limiteSchermata = Duration(seconds: 30);

void main() {
  late Directory cartella;
  late PowerSyncDatabase db;
  final rapporto = _Rapporto();

  setUpAll(() async {
    await initializeDateFormatting('it_IT');
    await caricaCaratteriDiProva();
  });

  setUp(() async {
    cartella = await Directory.systemTemp.createTemp('anni_test');
    db = PowerSyncDatabase(schema: schema, path: '${cartella.path}/prova.db');
    await db.initialize();
  });

  // Come negli altri test con schermate: il database non si chiude (le letture in
  // ascolto appena smontate lo terrebbero fermo), si cancella la cartella.
  tearDown(() => cartella.delete(recursive: true));

  Widget app() {
    final client = SupabaseClient(
      'http://localhost:54321',
      'chiave-di-prova',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    return Servizi(
      archivio: Archivio(db, utenteId: () => utenteProva),
      sinc: Sincronizzazione(db, client),
      child: const GestioneFondiApp(home: Guscio()),
    );
  }

  for (final anni in _durate) {
    testWidgets(
      '$anni anni di movimenti su tutti i settori: calcoli, scadenze e schermate',
      timeout: const Timeout(Duration(minutes: 25)),
      // nella CI gira solo la durata piu' corta, come guardia; le altre a richiesta
      skip: anni > 2 && Platform.environment['ANNI_COMPLETI'] == null,
      (tester) async {
        final oggi = DateTime.now();
        final misure = _Misure(anni, rapporto);
        final archivio = Archivio(db, utenteId: () => utenteProva);
        late DatiGenerati dati;
        await tester.runAsync(() async {
          dati = await generaAnni(db, anni: anni, oggi: oggi);
        });
        misure.numero('Movimenti generati', dati.movimenti);
        misure.tempo('Inserimento dei dati', dati.durataInserimento);

        try {
          await tester.runAsync(() => _calcoli(archivio, dati, misure));
          await tester.runAsync(() => _scadenzeDaiMovimenti(archivio, dati, misure));
          await _schermate(tester, app, archivio, dati, misure);
          await _telefono(tester, app, misure);
        } finally {
          for (final p in misure.problemi) {
            misure.nota('PROBLEMA: $p');
          }
          rapporto.stampa();
        }
        expect(misure.problemi, isEmpty, reason: 'Con $anni anni di dati:\n${misure.problemi.join('\n')}');
      },
    );
  }
}

/// I calcoli del cuore dell'app, uno per uno, con il tempo di ciascuno e
/// qualche controllo che i numeri tornino.
Future<void> _calcoli(Archivio archivio, DatiGenerati dati, _Misure misure) async {
  final oggi = dati.oggi;
  final annoScorso = oggi.year - 1;
  final inizioAnno = DateTime(annoScorso);
  final fineAnno = DateTime(annoScorso, 12, 31);
  final mese = DateTime(oggi.year, oggi.month);

  final conti = await misure.misura('Conti con saldo', () => archivio.conti().first);
  misure.numero('Conti', conti.length);
  for (final c in conti) {
    if (c.saldoCent != dati.saldiAttesi[c.id]) {
      misure.problema('saldo di ${c.nome}: ${c.saldoCent} invece di ${dati.saldiAttesi[c.id]}');
    }
  }

  final movimenti = await misure.misura(
    'Elenco movimenti (ultimi 5000)',
    () => archivio.movimenti(limite: 5000).first,
  );
  if (movimenti.length != (dati.movimenti < 5000 ? dati.movimenti : 5000)) {
    misure.problema('elenco movimenti: ${movimenti.length} righe');
  }
  await misure.misura('Albero delle categorie', () => archivio.categorie().first);
  await misure.misura('Totali del mese', () => archivio.totaliMese(mese).first);
  await misure.misura('Spese per categoria del mese', () => archivio.spesePerCategoria(mese).first);
  await misure.misura('Andamento 12 mesi', () => archivio.andamento(mesi: 12, oggi: oggi).first);
  await misure.misura(
    'Andamento ${dati.anni * 12} mesi',
    () => archivio.andamento(mesi: dati.anni * 12, oggi: oggi).first,
  );

  final analisiAnno = await misure.misura(
    'Analisi di un anno intero',
    () => archivio.analisi(da: inizioAnno, a: fineAnno).first,
  );
  var entrate = 0, uscite = 0;
  for (final e in analisiAnno.totali.entries) {
    if (!e.key.startsWith('$annoScorso-')) continue;
    entrate += e.value.entrateCent;
    uscite += e.value.usciteCent + e.value.accantonatoCent;
  }
  if (entrate != dati.entratePerAnno[annoScorso]) {
    misure.problema('analisi $annoScorso: entrate $entrate invece di ${dati.entratePerAnno[annoScorso]}');
  }
  if (uscite != dati.uscitePerAnno[annoScorso]) {
    misure.problema('analisi $annoScorso: uscite $uscite invece di ${dati.uscitePerAnno[annoScorso]}');
  }
  await misure.misura('Analisi di tutti gli anni', () => archivio.analisi(da: dati.inizio, a: oggi).first);

  final annoInBreve = ArchivioAnnoInBreve(archivio);
  await misure.misura('Il tuo anno (in corso)', () => annoInBreve.calcola(oggi.year));
  await misure.misura('Il tuo anno (scorso)', () => annoInBreve.calcola(annoScorso));

  final previsioni = await misure.misura('Previsione di fine mese', () => archivio.previsione.calcola());
  if (previsioni.isEmpty) misure.problema('previsione: nessun risultato');
  await misure.misura('Accuratezza della previsione', () => archivio.previsione.accuratezza());
  final spendibile = await misure.misura('Quanto posso spendere', () => archivio.spendibile.calcola());
  if (spendibile == null) misure.problema('spendibile: nessun risultato');
  final consigli = await misure.misura('Consigli', () => archivio.consigli.calcola());
  misure.numero('Consigli trovati', consigli.length);
  final salute = await misure.misura('Salute finanziaria', () => archivio.consigli.salute());
  misure.numero('Punteggio salute', salute.punteggio);
  await misure.misura('Storico del punteggio', () => archivio.consigli.storicoPunteggio());
  await misure.misura('Piano di risparmio', () => archivio.pianoRisparmio.calcola());
  final stagionalita = await misure.misura('Stagionalita\'', () => archivio.stagionalita.calcola());
  misure.testo(
    'Stagionalita\' affidabile',
    stagionalita == null ? 'no' : (stagionalita.affidabile ? 'si\'' : 'no'),
  );
  if (stagionalita != null) {
    misure.testo('Mesi cari', stagionalita.cari.map((m) => nomeMese(m.mese)).join(', '));
  }

  await misure.misura(
    'Patrimonio 12 mesi',
    () => archivio.patrimonio.calcola(dal: DateTime(oggi.year - 1, oggi.month, oggi.day), al: oggi),
  );
  await misure.misura(
    'Patrimonio tutti gli anni',
    () => archivio.patrimonio.calcola(dal: dati.inizio, al: oggi),
  );

  final resoconto = await misure.misura(
    'Resoconto di un anno (dati)',
    () => archivio.resoconto(da: inizioAnno, a: fineAnno),
  );
  final nellAnno = await archivio.db.get(
    "SELECT COUNT(*) AS n FROM transactions WHERE data >= ? AND data <= ? AND stato = 'registrato'",
    ['$annoScorso-01-01', '$annoScorso-12-31'],
  );
  if (resoconto.righe.length != nellAnno['n']) {
    misure.problema('resoconto $annoScorso: ${resoconto.righe.length} righe invece di ${nellAnno['n']}');
  }
  final excel = await misure.misura(
    'Resoconto di un anno in Excel',
    () async => fileResoconto(resoconto, pdf: false),
  );
  misure.numero('Excel di un anno (KB)', excel.length ~/ 1024);
  final pdf = await misure.misura(
    'Resoconto di un anno in PDF',
    () async => fileResoconto(resoconto, pdf: true),
  );
  misure.numero('PDF di un anno (KB)', pdf.length ~/ 1024);

  await misure.misura(
    'Flusso dei soldi (12 mesi)',
    () => archivio.flusso(da: DateTime(oggi.year - 1, oggi.month), a: oggi).first,
  );
  await misure.misura('Calendario delle spese', () => archivio.calendario(mese).first);
  final giacenze = await misure.misura(
    'ISEE, bollo e interessi',
    () => archivio.giacenze.calcola(annoScorso),
  );
  final perIsee = conti.where((c) => tipiContoIsee.contains(c.tipo)).length;
  if (giacenze.conti.length != perIsee) {
    misure.problema('giacenze: ${giacenze.conti.length} conti invece di $perIsee');
  }
  await misure.misura('Spese di coppia', () => archivio.coppia.calcola());
  await misure.misura(
    'Resoconto di coppia del mese',
    () => archivio.coppia.resoconto(DateTime(oggi.year, oggi.month - 1)),
  );
  await misure.misura('Budget del mese', () => archivio.piani.budgetDelMese(dati.personale));
  await misure.misura('Dove vanno le entrate', () => archivio.piani.assegnazione(dati.personale));
  await misure.misura('Suggerimenti di budget', () => archivio.piani.suggerimenti(dati.personale));
  await misure.misura('Riepilogo del mese (avvisi)', () => archivio.avvisi.riepilogoMese());
  await misure.misura('Riepilogo della settimana (avvisi)', () => archivio.avvisi.riepilogoSettimana());
  await misure.misura('Acquisti durevoli (garanzie)', () => archivio.garanzie.proposte().first);
  final rate = await misure.misura('Acquisti a rate proposti', () => archivio.rate.proposte());
  misure.numero('Piani a rate proposti', rate.length);
  if (rate.isEmpty) misure.problema('rate: nessun piano Klarna proposto (ce n\'e\' sempre uno a meta\')');

  // contanti: prestiti a un amico, uno all'anno, tutti resi tranne l'ultimo
  final contanti = dati.conti['contanti']!;
  for (var anno = dati.inizio.year + 1; anno <= oggi.year; anno++) {
    final data = DateTime(anno, 3, 10);
    if (data.isAfter(oggi)) break;
    await archivio.contanti.prestito(
      contoId: contanti,
      persona: 'Luca',
      importoCent: 5000,
      prestato: true,
      data: data,
      descrizione: 'cena',
    );
    if (anno == oggi.year) break;
    final aperti = await archivio.amici.delConto(contanti);
    await archivio.contanti.reso(contoId: contanti, p: aperti.first, data: DateTime(anno, 5, 2));
  }
  final quadro = await misure.misura('Pagina contanti (dati)', () => archivio.contanti.quadro(contanti));
  if (quadro == null || quadro.prestiti.length != 1) {
    misure.problema('contanti: prestiti aperti ${quadro?.prestiti.length}, ne serviva 1');
  }
  await misure.misura('Amici e rimborsi', () => archivio.amici.elenco());

  // un viaggio ad agosto: i movimenti di quei giorni vanno proposti
  final anno = oggi.month > 8 ? oggi.year : oggi.year - 1;
  final viaggio = await archivio.viaggi.crea(
    spaceId: dati.personale,
    nome: 'Mare $anno',
    dal: DateTime(anno, 8, 4),
    al: DateTime(anno, 8, 15),
    budgetCent: 200000,
  );
  final viaggi = await archivio.viaggi.elenco();
  final daAggiungere = await misure.misura(
    'Movimenti da aggiungere al viaggio',
    () => archivio.viaggi.daAggiungere(viaggi.firstWhere((v) => v.id == viaggio)).first,
  );
  if (daAggiungere.length < 6) {
    misure.problema('viaggio: ${daAggiungere.length} movimenti proposti, almeno 6 attesi');
  }

  final backup = await misure.misura('Backup completo', () => ArchivioBackup(archivio).crea());
  misure.numero('Backup (KB)', backup.byte.length ~/ 1024);
  if (backup.movimenti != dati.movimenti + 2 * (oggi.year - dati.inizio.year) - 1) {
    // ogni prestito e' un movimento, ogni restituzione un altro
    misure.nota('backup: ${backup.movimenti} movimenti (generati ${dati.movimenti} piu\' i prestiti)');
  }
}

/// Il riconoscimento automatico delle scadenze su 13 mesi di movimenti:
/// deve proporre ogni voce del catalogo che ha abbastanza pagamenti; poi le
/// salva tutte e controlla abbonamenti, rincari e mensilita' extra.
Future<void> _scadenzeDaiMovimenti(Archivio archivio, DatiGenerati dati, _Misure misure) async {
  final proposte = await misure.misura('Riconoscimento delle scadenze', () => archivio.scadenze.proposte());
  misure.numero('Scadenze proposte', proposte.length);
  final attese = dati.voci.where((v) => v.attesaProposta).toList();
  misure.numero('Voci del catalogo attese', attese.length);
  final mancanti = <String>[];
  final trovate = <VoceGenerata, RicorrenzaProposta>{};
  for (final v in attese) {
    final p = proposte
        .where((p) => p.testo == normalizzaTesto(v.descrizione) && p.accountId == v.contoId)
        .firstOrNull;
    if (p == null) {
      mancanti.add('${v.voce.chiave} "${v.descrizione}"');
    } else {
      trovate[v] = p;
      if (p.frequenza.unita != v.voce.frequenza.unita ||
          p.frequenza.intervallo != v.voce.frequenza.intervallo) {
        misure.problema(
          '${v.voce.chiave}: frequenza ${p.frequenza.toRrule()} invece di ${v.voce.frequenza.toRrule()}',
        );
      }
    }
  }
  misure.numero('Voci attese trovate', trovate.length);
  if (mancanti.isNotEmpty) misure.problema('scadenze non proposte: ${mancanti.join(', ')}');
  final nonAttese = dati.voci.where((v) => !v.attesaProposta && v.motivoNonAttesa != null).toList();
  misure.testo(
    'Voci non proposte per regola',
    '${nonAttese.length} (${nonAttese.map((v) => v.motivoNonAttesa!.split(',').first).toSet().join('; ')})',
  );

  // le salva tutte, come farebbe l'utente con "Aggiungi"
  final cronometro = Stopwatch()..start();
  final idPer = <VoceGenerata, String>{};
  for (final e in trovate.entries) {
    final (id, _) = await archivio.scadenze.salva(
      spaceId: e.value.spaceId,
      tipo: e.key.voce.tipo,
      nome: e.value.nome,
      importoCent: e.value.importoCent,
      importoStimato: e.value.importoVariabile,
      frequenza: e.value.frequenza,
      inizio: e.value.inizio,
      accountId: e.value.accountId,
      categoryId: e.value.categoryId,
      testo: e.value.testo,
      movimentiDaCollegare: e.value.movimenti,
    );
    idPer[e.key] = id;
  }
  misure.tempo('Salvataggio di ${trovate.length} scadenze', cronometro.elapsed);
  final elenco = await misure.misura('Elenco scadenze', () => archivio.scadenze.elenco());
  if (elenco.length != trovate.length) {
    misure.problema('elenco scadenze: ${elenco.length} invece di ${trovate.length}');
  }
  final dopo = await misure.misura('Riconoscimento dopo il salvataggio', () => archivio.scadenze.proposte());
  final riproposte = [
    for (final p in dopo)
      if (trovate.values.any((t) => t.testo == p.testo)) p.nome,
  ];
  if (riproposte.isNotEmpty) misure.problema('riproposte scadenze gia\' salvate: ${riproposte.join(', ')}');

  // tre abbonamenti rincarano del 10%: il controllo deve accorgersene
  final rincarate = <String>[];
  for (final v in trovate.keys.where((v) => v.voce.tipo == 'abbonamento' && !v.voce.stimato).take(3)) {
    final p = trovate[v]!;
    final nuovo = (p.importoCent * 1.10).round();
    await archivio.db.execute(
      '''
      INSERT INTO transactions (id, space_id, account_id, tipo, stato, data, importo_cent, valuta, importo_eur_cent,
        descrizione, recurrence_id, pagato_da, created_by)
      VALUES (?, ?, ?, 'uscita', 'registrato', ?, ?, 'EUR', ?, ?, ?, ?, ?)
      ''',
      [
        '${idPer[v]!.substring(0, 8)}-rinc-4000-8000-000000000000',
        p.spaceId,
        p.accountId,
        _data(dati.oggi),
        nuovo,
        nuovo,
        p.nome,
        idPer[v],
        p.spaceId == dati.personale ? utenteProva : null,
        utenteProva,
      ],
    );
    rincarate.add(p.nome);
  }
  final controllo = await misure.misura(
    'Controllo abbonamenti',
    () => archivio.controlloAbbonamenti(oggi: () => dati.oggi).first,
  );
  misure.numero('Abbonamenti sotto controllo', controllo.abbonamenti.length);
  misure.numero('Rincari trovati', controllo.rincari.length);
  for (final nome in rincarate) {
    if (!controllo.rincari.any((r) => r.voce.nome == nome)) misure.problema('rincaro non visto: $nome');
  }
  misure.numero('Bollette piu\' alte del solito', controllo.bollette.length);
  misure.numero('Doppioni', controllo.doppioni.length);
  if (controllo.doppioni.isNotEmpty) {
    misure.nota(
      'doppioni: ${controllo.doppioni.map((d) => '${d.motivo}: ${d.voci.map((v) => v.nome).join(' + ')}').join('; ')}',
    );
  }

  final mensilita = await misure.misura(
    'Tredicesima e quattordicesima',
    () => archivio.scadenze.proposteMensilita(),
  );
  misure.numero('Mensilita\' extra proposte', mensilita.length);
  final rateInCorso = await misure.misura('Rate in corso', () => archivio.rate.inCorso());
  misure.numero('Rate in corso', rateInCorso.piani.length);
}

/// Le cinque aree, le loro schede e le pagine piu' pesanti, su uno schermo da PC.
Future<void> _schermate(
  WidgetTester tester,
  Widget Function() app,
  Archivio archivio,
  DatiGenerati dati,
  _Misure misure,
) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  Future<void> schermata(
    String nome,
    Future<void> Function() apri,
    Finder attesa, {
    Duration limite = _limiteSchermata,
  }) async {
    final cronometro = Stopwatch()..start();
    await apri();
    final trovato = await _aspetta(tester, attesa, limite);
    cronometro.stop();
    misure.tempo('Schermata: $nome', cronometro.elapsed, limite: _limiteSchermata);
    if (!trovato) {
      misure.problema(
        'schermata $nome: contenuto non comparso entro ${limite.inSeconds} s; a schermo: ${_testiVisibili(tester)}',
      );
    }
    final errore = tester.takeException();
    if (errore != null) misure.problema('schermata $nome: $errore');
  }

  await schermata('Cruscotto', () => tester.pumpWidget(app()), find.text('Saldo disponibile'));

  // la lista costruisce solo le righe che si vedono: si aspetta una riga qualunque
  await schermata(
    'Movimenti',
    () => _vaiA(tester, 1),
    find.byType(RigaVoce),
    limite: const Duration(minutes: 2),
  );
  {
    // scorre tutto l'elenco fino in fondo
    final cronometro = Stopwatch()..start();
    final elenco = find.byType(Scrollable).first;
    for (var i = 0; i < 40; i++) {
      await tester.drag(elenco, const Offset(0, -3000));
      await tester.pump();
    }
    await _attendi(tester);
    misure.tempo('Movimenti: scorrere fino in fondo (40 pagine)', cronometro.elapsed);
    final errore = tester.takeException();
    if (errore != null) misure.problema('movimenti scorrendo: $errore');
  }

  await schermata('Pianifica', () => _vaiA(tester, 2), find.text('Scadenze'));
  final schedePiani = find.descendant(of: find.byType(Piani), matching: find.byType(TabBarView));
  for (final (i, nome) in [
    'Scadenze',
    'Piano di risparmio',
    'Budget del mese',
    'Obiettivi',
    'Da mettere da parte',
    'Viaggi',
  ].indexed) {
    if (i == 0) continue;
    await schermata('Pianifica > $nome', () async {
      DefaultTabController.of(tester.element(schedePiani)).animateTo(i);
      await tester.pump(const Duration(milliseconds: 400));
    }, find.byType(Piani));
    await _caricato(tester);
  }

  await schermata('Analisi', () => _vaiA(tester, 3), find.text('Questo mese'));
  final schedeAnalisi = find.descendant(of: find.byType(Analisi), matching: find.byType(TabBarView));
  for (final (i, nome) in ['Mese', 'Anno', 'Flusso dei soldi', 'Calendario'].indexed) {
    if (i == 0) continue;
    await schermata('Analisi > $nome', () async {
      DefaultTabController.of(tester.element(schedeAnalisi)).animateTo(i);
      await tester.pump(const Duration(milliseconds: 400));
    }, find.byType(Analisi));
    await _caricato(tester);
  }

  await schermata('Profilo', () => _vaiA(tester, 4), find.text('Cambia password'));
  await _vaiA(tester, 0);
  await _aspetta(tester, find.text('Saldo disponibile'), _limiteSchermata);

  BuildContext contesto() => tester.element(find.byType(Guscio));
  NavigatorState navigatore() => tester.state<NavigatorState>(find.byType(Navigator).first);
  final oggi = dati.oggi;
  final pagine = <(String, Future<void> Function(), Finder)>[
    ('Quanto posso spendere', () => apriSpendibile(contesto()), find.text('Quanto posso spendere')),
    ('Salute finanziaria', () => apriSalute(contesto()), find.text('Salute finanziaria')),
    ('Previsione di fine mese', () => apriPrevisione(contesto()), find.text('Previsione di fine mese')),
    ('Consigli', () => apriConsigli(contesto()), find.text('Consigli')),
    ('Controllo abbonamenti', () => apriControlloAbbonamenti(contesto()), find.text('Controllo abbonamenti')),
    ('Patrimonio netto', () => apriPatrimonio(contesto()), find.text('Patrimonio netto')),
    ('Piano di risparmio', () => apriPianoRisparmio(contesto()), find.text('Piano di risparmio')),
    ('Il tuo anno', () => apriIlTuoAnno(contesto(), oggi.year), find.text('Il tuo ${oggi.year}')),
    ('ISEE, bollo e interessi', () => apriGiacenze(contesto()), find.text('ISEE, bollo e interessi')),
    ('Calendario', () => apriCalendario(contesto()), find.text('Calendario')),
    ('Spese di coppia', () => apriCoppia(contesto()), find.text('Spese di coppia')),
    ('Amici e rimborsi', () => apriAmici(contesto()), find.text('Amici e rimborsi')),
    ('Viaggi ed eventi', () => apriViaggi(contesto()), find.text('Viaggi ed eventi')),
    ('Garanzie', () => apriGaranzie(contesto()), find.text('Garanzie')),
    ('Contanti', () => apriContanti(contesto(), dati.conti['contanti']!), find.text('Contanti disponibili')),
    ('Conto deposito', () => apriContoDeposito(contesto(), dati.conti['deposito']!), find.text('Deposito')),
    (
      'Acquisti a rate',
      () => Navigator.of(contesto()).push(MaterialPageRoute<void>(builder: (_) => const PaginaRate())),
      find.text('Acquisti a rate'),
    ),
    ('Simulatore', () => apriSimulatore(contesto()), find.text('E se…')),
    ('Esporta il resoconto', () => apriEsportazione(contesto()), find.text('Esporta il resoconto')),
  ];
  for (final (nome, apri, attesa) in pagine) {
    await schermata(nome, () async {
      // ignore: unawaited_futures
      apri();
      await tester.pump();
    }, attesa);
    navigatore().pop();
    await _attendi(tester);
    final errore = tester.takeException();
    if (errore != null) misure.problema('chiudendo $nome: $errore');
  }

  await _chiudi(tester);
}

/// Le tre schermate piu' dense anche sul telefono: niente deve uscire dai bordi.
Future<void> _telefono(WidgetTester tester, Widget Function() app, _Misure misure) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(app());
  for (final (nome, indice, attesa) in [
    ('Cruscotto', 0, find.text('Saldo disponibile')),
    ('Movimenti', 1, find.byType(RigaVoce)),
    ('Analisi', 3, find.text('Questo mese')),
  ]) {
    final cronometro = Stopwatch()..start();
    if (indice != 0) await _vaiA(tester, indice);
    final trovato = await _aspetta(tester, attesa, _limiteSchermata);
    misure.tempo('Telefono: $nome', cronometro.elapsed, limite: _limiteSchermata);
    if (!trovato) {
      misure.problema('telefono, $nome: contenuto non comparso; a schermo: ${_testiVisibili(tester)}');
    }
    final errore = tester.takeException();
    if (errore != null) misure.problema('telefono, $nome: $errore');
  }
  await _chiudi(tester);
}

/// I primi testi a schermo, per capire dove si e' fermata una schermata.
String _testiVisibili(WidgetTester tester) => find
    .byType(Text)
    .evaluate()
    .map((e) => (e.widget as Text).data)
    .whereType<String>()
    .where((t) => t.trim().isNotEmpty)
    .take(25)
    .join(' | ');

/// Va all'area [indice] della barra (telefono) o della colonna laterale (PC),
/// senza passare dal testo: nella colonna estesa l'etichetta compare due volte.
Future<void> _vaiA(WidgetTester tester, int indice) async {
  final rail = find.byType(NavigationRail);
  if (rail.evaluate().isNotEmpty) {
    tester.widget<NavigationRail>(rail).onDestinationSelected!(indice);
  } else {
    tester.widget<NavigationBar>(find.byType(NavigationBar)).onDestinationSelected!(indice);
  }
  await tester.pump();
}

/// Lascia lavorare il database (che gira fuori dal tempo finto dei test) e ridisegna.
Future<void> _attendi(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Aspetta che spariscano le rotelle di caricamento (al massimo qualche secondo).
Future<void> _caricato(WidgetTester tester) async {
  bool caricando() =>
      find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
      find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
  for (var i = 0; i < 40 && caricando(); i++) {
    await _attendi(tester);
  }
}

/// Aspetta che compaia [f], a passi di 25 ms; true se e' comparso entro [limite].
Future<bool> _aspetta(WidgetTester tester, Finder f, Duration limite) async {
  final cronometro = Stopwatch()..start();
  await tester.pump();
  while (!_trovato(f)) {
    if (cronometro.elapsed > limite) return false;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 25));
  }
  return true;
}

bool _trovato(Finder f) {
  try {
    return f.evaluate().isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Smonta le schermate, cosi' le letture in ascolto sul database si chiudono.
Future<void> _chiudi(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _attendi(tester);
}

String _data(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Le misure di una durata: tempi, numeri e problemi.
class _Misure {
  _Misure(this.anni, this.rapporto);
  final int anni;
  final _Rapporto rapporto;
  final problemi = <String>[];
  final note = <String>[];

  Future<T> misura<T>(String nome, Future<T> Function() f) async {
    final cronometro = Stopwatch()..start();
    try {
      return await f();
    } catch (e) {
      problemi.add('$nome: $e');
      rethrow;
    } finally {
      tempo(nome, cronometro.elapsed, limite: _limiteCalcolo);
    }
  }

  void tempo(String nome, Duration d, {Duration? limite}) {
    rapporto.segna(nome, anni, _formato(d));
    if (limite != null && d > limite) problemi.add('$nome: ${_formato(d)} (limite ${limite.inSeconds} s)');
  }

  void numero(String nome, int n) => rapporto.segna(nome, anni, '$n');
  void testo(String nome, String t) => rapporto.segna(nome, anni, t);
  void problema(String p) => problemi.add(p);
  void nota(String n) => rapporto.nota(anni, n);

  static String _formato(Duration d) => d.inMilliseconds < 1000
      ? '${d.inMilliseconds} ms'
      : '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';
}

/// La tabella finale: una riga per misura, una colonna per durata.
class _Rapporto {
  final _righe = <String, Map<int, String>>{};
  final _note = <int, List<String>>{};

  void segna(String nome, int anni, String valore) => (_righe[nome] ??= {})[anni] = valore;
  void nota(int anni, String n) => (_note[anni] ??= []).add(n);

  void stampa() {
    final b = StringBuffer()
      ..writeln('| Misura | ${_durate.map((a) => '$a anni').join(' | ')} |')
      ..writeln('|---|${_durate.map((_) => '---:').join('|')}|');
    for (final e in _righe.entries) {
      b.writeln('| ${e.key} | ${_durate.map((a) => e.value[a] ?? '').join(' | ')} |');
    }
    for (final e in _note.entries) {
      for (final n in e.value) {
        b.writeln('\nNota (${e.key} anni): $n');
      }
    }
    final testo = b.toString();
    // ignore: avoid_print
    print(testo);
    if (Platform.environment['RAPPORTO_ANNI'] case final percorso?) File(percorso).writeAsStringSync(testo);
  }
}
