// Banco di prova comune (generato dividendo widget_test.dart): database, finti, aiuti.
// I test importano tutto_schermo.dart.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fondi_core/fondi_core.dart';
import 'package:gestione_fondi/dati/aggiornamenti.dart';
import 'package:gestione_fondi/dati/archivio.dart';
import 'package:gestione_fondi/dati/blocco.dart';
import 'package:gestione_fondi/dati/lettura_scontrini.dart';
import 'package:gestione_fondi/dati/notifiche.dart';
import 'package:gestione_fondi/dati/schema.dart';
import 'package:gestione_fondi/dati/scontrini.dart';
import 'package:gestione_fondi/dati/segnalazioni.dart';
import 'package:gestione_fondi/dati/servizi.dart';
import 'package:gestione_fondi/dati/sincronizzazione.dart';
import 'package:gestione_fondi/guscio.dart';
import 'package:gestione_fondi/main.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart' hide Column;
import 'package:supabase_flutter/supabase_flutter.dart' show AuthClientOptions, SupabaseClient;



class CanaleFinto implements CanaleNotifiche {
  final mostrate = <String>[];

  @override
  bool get programmabile => false;

  @override
  Future<void> inizializza() async {}

  @override
  Future<bool> chiediPermesso() async => true;

  @override
  Future<void> mostra(int id, String titolo, String testo, {bool avviso = false}) async => mostrate.add(titolo);

  @override
  Future<void> programma(List<Promemoria> promemoria) async {}
}

/// Fonte delle versioni che risponde sempre con lo stesso numero.
class FonteVersioneFissa implements FonteVersioni {
  FonteVersioneFissa(this.numero, {this.conFile = false});
  final int numero;

  /// Con il link diretto al file da scaricare (installer o APK).
  final bool conFile;

  @override
  Future<VersioneDisponibile?> ultima() async => VersioneDisponibile(
    numero,
    Uri.parse('https://github.com/esempio/releases/tag/build-$numero'),
    scarica: conFile
        ? Uri.parse('https://github.com/esempio/releases/download/build-$numero/GestioneFondi-Setup.exe')
        : null,
  );
}

/// Lettore di scontrini che restituisce sempre la stessa foto.
class LettoreFinto implements LettoreScontrini {
  LettoreFinto(this.foto);
  final FotoScontrino foto;
  bool? galleria;

  @override
  Future<FotoScontrino?> scatta({bool galleria = false}) async {
    this.galleria = galleria;
    return foto;
  }
}

late Directory cartella;
late PowerSyncDatabase db;

/// Lascia lavorare il database (che gira fuori dal tempo finto dei test) e ridisegna.
/// Sempre 10 giri da 50 ms: molti test controllano lo schermo subito dopo, e
/// sotto carico (CI) un'attesa che si ferma "quando sembra fermo" li rende
/// instabili. Per aspettare una cosa precisa ci sono [aspetta] e [finche].
Future<void> attendi(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Le attese sotto fanno almeno i giri di sempre e, se la cosa attesa non e'
/// ancora arrivata, continuano fino a qualche secondo vero: sotto carico (CI)
/// il database puo' essere lento.
bool _ancora(int giri, int minimo, Stopwatch s, int secondi) =>
    giri < minimo || s.elapsed < Duration(seconds: secondi);

/// Legge dal database facendo intanto girare lo schermo: una lettura diretta con
/// runAsync può restare in coda dietro alle letture della UI, ferme nel tempo finto.
Future<T> leggi<T>(WidgetTester tester, Future<T> Function() lettura) async {
  var fatta = false;
  final futuro = lettura();
  futuro.whenComplete(() => fatta = true).ignore();
  final orologio = Stopwatch()..start();
  for (var i = 0; !fatta && _ancora(i, 20, orologio, 15); i++) {
    await attendi(tester);
  }
  return futuro;
}

/// Aspetta che compaia [f] (il database lavora fuori dal tempo finto).
Future<void> aspetta(WidgetTester tester, Finder f) async {
  final orologio = Stopwatch()..start();
  for (var i = 0; f.evaluate().isEmpty && _ancora(i, 10, orologio, 8); i++) {
    await attendi(tester);
  }
}

/// Lascia lavorare il database finche' [condizione] e' vera (al massimo 10 s veri).
Future<void> finche(WidgetTester tester, bool Function() condizione) async {
  final orologio = Stopwatch()..start();
  for (var i = 0; condizione() && _ancora(i, 8, orologio, 10); i++) {
    await attendi(tester);
  }
}

/// Come [aspetta], ma finche' [f] non sparisce.
Future<void> aspettaCheSparisca(WidgetTester tester, Finder f) async {
  final orologio = Stopwatch()..start();
  for (var i = 0; f.evaluate().isNotEmpty && _ancora(i, 6, orologio, 5); i++) {
    await attendi(tester);
  }
}

/// Sceglie [voce] dal menu "Altre azioni" (i tre puntini) della pagina in cima.
Future<void> dalMenu(WidgetTester tester, String voce) async {
  await tester.tap(find.byTooltip('Altre azioni').last);
  // non pumpAndSettle: sotto puo' girare un indicatore di caricamento
  await _animazione(tester);
  await tester.tap(find.text(voce).last);
  await attendi(tester);
}

/// Apre il foglio "Aggiungi" dal bottone + della pagina in vista e sceglie
/// [voce] (Spesa, Entrata, Trasferimento, Scontrino o Scadenza).
Future<void> aggiungi(WidgetTester tester, String voce) async {
  await tester.tap(find.byType(FloatingActionButton).last);
  await _animazione(tester);
  await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text(voce)));
  await attendi(tester);
}

/// Lascia finire l'apertura o la chiusura di un menu (300 ms circa).
Future<void> _animazione(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Sceglie la sezione (Tutto, Personale o il nome della coppia) dalla
/// pastiglia in alto a destra.
Future<void> scegliSezione(WidgetTester tester, String nome) async {
  await tester.tap(find.byTooltip(RegExp('^Quali conti guardare')).last);
  await _animazione(tester);
  await tester.tap(find.descendant(of: find.byType(PopupMenuItem<Sezione>), matching: find.text(nome)).last);
  await _animazione(tester);
}

/// Smonta le schermate, cosi' le letture in ascolto sul database si chiudono.
Future<void> chiudi(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await attendi(tester);
}

Widget app({
  GestorePromemoria Function(Archivio)? promemoria,
  ArchivioScontrini? scontrini,
  ArchivioSegnalazioni? segnalazioni,
  GestoreBlocco? blocco,
  ControlloAggiornamenti? aggiornamenti,
  LettoreScontrini? lettore,
  Widget home = const Guscio(),
  String server = 'http://localhost:54321',
}) {
  // client che non viene mai usato per la rete in questi test
  final client = SupabaseClient(
    server,
    'chiave-di-prova',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  final archivio = Archivio(db, utenteId: () => '11111111-1111-1111-1111-111111111111');
  return Servizi(
    archivio: archivio,
    sinc: Sincronizzazione(db, client),
    promemoria: promemoria?.call(archivio),
    scontrini: scontrini,
    segnalazioni: segnalazioni,
    blocco: blocco,
    aggiornamenti: aggiornamenti,
    lettore: lettore,
    child: GestioneFondiApp(home: home),
  );
}

/// Da chiamare all'inizio di main(): database nuovo per ogni test.
void preparaBanco() {
  setUpAll(() => initializeDateFormatting('it_IT'));
  setUp(() async {
    cartella = await Directory.systemTemp.createTemp('widget_test');
    db = PowerSyncDatabase(schema: schema, path: '${cartella.path}/prova.db');
    await db.initialize();
  });
  // Il database non viene chiuso: le letture aperte durante il tempo finto dei
  // widget test lo terrebbero in attesa. La cartella temporanea viene rimossa.
  tearDown(() => cartella.delete(recursive: true));
}

class ImprontaFinta implements Biometria {
  var esito = EsitoBiometria.riuscita;
  var chiamate = 0;

  @override
  String get nome => 'l\'impronta';

  @override
  Future<bool> disponibile() async => true;

  @override
  Future<EsitoBiometria> verifica(String motivo) async {
    chiamate++;
    return esito;
  }
}

/// Tabella "segnalazioni" finta per i test dei widget.
class ScrittoreSegnalazioniFinto implements ScrittoreSegnalazioni {
  final righe = <Map<String, dynamic>>[];
  Object? errore;

  @override
  Future<void> inserisci(Map<String, dynamic> riga) async {
    if (errore != null) throw errore!;
    righe.add(riga);
  }
}
