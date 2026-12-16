import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, rootBundle;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'comune/tema.dart';
import 'configurazione.dart';
import 'dati/archivio.dart';
import 'dati/accessibilita.dart';
import 'dati/aspetto.dart';
import 'dati/aggiornamenti.dart';
import 'dati/avvisi.dart';
import 'dati/banca.dart';
import 'dati/blocco.dart';
import 'dati/cifratura.dart';
import 'dati/coppia.dart';
import 'dati/interessi_deposito.dart';
import 'dati/lettura_scontrini.dart';
import 'dati/notifiche.dart';
import 'dati/pubblicita.dart';
import 'dati/schema.dart';
import 'dati/scontrini.dart';
import 'dati/segnalazioni.dart';
import 'dati/servizi.dart';
import 'dati/sfondo.dart';
import 'dati/sincronizzazione.dart';
import 'schermate/blocco.dart';
import 'schermate/cancello.dart';
import 'dati/registro.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('it_IT');
  // licenza del carattere Inter, elencata con quelle dei pacchetti
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Inter'], await rootBundle.loadString('assets/font/OFL.txt'));
  });

  await Supabase.initialize(url: Configurazione.supabaseUrl, publishableKey: Configurazione.supabaseChiave);
  final client = Supabase.instance.client;

  final supporto = kIsWeb ? null : (await getApplicationSupportDirectory()).path;
  if (supporto != null) await Registro.avvia(Directory(supporto));
  // gli errori imprevisti finiscono nel registro (Profilo > Avanzate > Registro degli errori)
  FlutterError.onError = (dettagli) {
    FlutterError.presentError(dettagli);
    Registro.errore('Errore dello schermo', dettagli.exception, dettagli.stack);
  };
  PlatformDispatcher.instance.onError = (errore, pila) {
    Registro.errore('Errore imprevisto', errore, pila);
    return true;
  };
  final percorso = supporto == null ? 'gestione_fondi.db' : p.join(supporto, 'gestione_fondi.db');
  // database cifrato con la chiave nel portachiavi del sistema (non sul web)
  final cifratura = kIsWeb ? null : await preparaCifratura(percorso, CustodeChiaveSistema());
  final db = PowerSyncDatabase(schema: schema, path: percorso, encryption: cifratura);
  await db.initialize();

  final sinc = Sincronizzazione(db, client);
  final archivio = Archivio(db, utenteId: () => sinc.utenteId);
  await archivio.caricaSezione();

  final promemoria = NotificheDiSistema.supportato ? GestorePromemoria(archivio, NotificheDiSistema()) : null;
  final avvisi = NotificheDiSistema.supportato
      ? GestoreAvvisi(
          archivio,
          NotificheDiSistema(),
          inPrimoPiano: () => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
        )
      : null;

  final banca = SincronizzatoreBanca(archivio, PonteBancaSupabase(client));
  final scontrini = supporto == null
      ? null
      : ArchivioScontrini(
          db,
          cartella: Directory(p.join(supporto, 'scontrini')),
          remoto: StorageSupabase(client),
        );

  final segnalazioni = ArchivioSegnalazioni(db, scrittore: ScrittoreSegnalazioniSupabase(client));
  final aggiornamenti = ControlloAggiornamenti(db, FonteVersioniSupabase(client));
  final blocco = GestoreBlocco(db, biometria: kIsWeb ? null : BiometriaDispositivo());
  await blocco.carica();
  final aspetto = Aspetto(db);
  await aspetto.carica();
  final accessibilita = Accessibilita(db);
  await accessibilita.carica();

  runApp(
    Servizi(
      archivio: archivio,
      sinc: sinc,
      promemoria: promemoria,
      avvisi: avvisi,
      banca: banca,
      scontrini: scontrini,
      segnalazioni: segnalazioni,
      blocco: blocco,
      aggiornamenti: aggiornamenti,
      lettore: lettoreDelDispositivo(),
      aspetto: aspetto,
      accessibilita: accessibilita,
      child: const GestioneFondiApp(),
    ),
  );

  avvisi?.avvia();
  // pubblicita' (solo Android): consenso GDPR con il modulo di Google, poi i banner
  if (Pubblicita.supportata) {
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(Pubblicita.istanza.avvia()));
  }
  // spese personali che le regole della coppia segnano come spese di coppia
  DivisioneAutomatica(archivio).avvia();
  // interessi dei conti deposito, ogni giorno come la banca
  InteressiAutomatici(archivio).avvia();
  // telefono: banca e avvisi anche ad app chiusa; se parte con l'app aperta, aggiorna lei
  LavoroInSfondo.ascolta(() async {
    await SincronizzatoreBanca(
      archivio,
      PonteBancaSupabase(client, inSfondo: true),
    ).aggiornaTutti(ogni: intervalloSfondo - const Duration(minutes: 30));
    await banca.ricarica();
    await avvisi?.controlla();
  });
  unawaited(archivio.avvisi.inSfondo().then((attivo) => LavoroInSfondo.imposta(attivo: attivo)));

  if (promemoria != null) {
    promemoria.avvia();
    // dopo il primo disegno: su Android 13+ compare la richiesta di permesso
    unawaited(
      Future<void>.delayed(const Duration(seconds: 2), () async {
        try {
          if (await archivio.promemoria.attivi()) await promemoria.canale.chiediPermesso();
        } catch (e) {
          Registro.avviso('Permesso notifiche non chiesto', e);
        }
        await promemoria.aggiorna();
      }),
    );
  }
}

class GestioneFondiApp extends StatelessWidget {
  const GestioneFondiApp({super.key, this.home = const Cancello(), this.modo = ThemeMode.system});

  final Widget home;

  /// Chiaro, scuro o come il sistema.
  final ThemeMode modo;

  @override
  Widget build(BuildContext context) {
    final servizi = Servizi.maybeOf(context);
    final aspetto = servizi?.aspetto;
    final accessibilita = servizi?.accessibilita;
    final ascolta = <Listenable>[?aspetto, ?accessibilita];
    if (ascolta.isEmpty) return _app(modo, const ImpostazioniAccessibilita());
    return ListenableBuilder(
      listenable: Listenable.merge(ascolta),
      builder: (context, _) =>
          _app(aspetto?.value ?? modo, accessibilita?.value ?? const ImpostazioniAccessibilita()),
    );
  }

  Widget _app(ThemeMode modo, ImpostazioniAccessibilita accessibilita) {
    return MaterialApp(
      title: 'Gestione Fondi',
      debugShowCheckedModeBanner: false,
      locale: const Locale('it', 'IT'),
      supportedLocales: const [Locale('it', 'IT')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: TemaApp.chiaro(altoContrasto: accessibilita.altoContrasto),
      darkTheme: TemaApp.scuro(altoContrasto: accessibilita.altoContrasto),
      // quando il sistema chiede il contrasto alto (Windows, iPhone), l'app lo segue
      highContrastTheme: TemaApp.chiaro(altoContrasto: true),
      highContrastDarkTheme: TemaApp.scuro(altoContrasto: true),
      themeMode: modo,
      home: home,
      // Esc chiude anche le pagine intere, non solo dialoghi e fogli
      shortcuts: _scorciatoie,
      actions: {
        ...WidgetsApp.defaultActions,
        _ChiudiIntent: CallbackAction<_ChiudiIntent>(onInvoke: _chiudi),
      },
      builder: (context, child) {
        // PIN o impronta sopra a tutte le pagine
        final pagina = CopriBlocco(child: child ?? const SizedBox.shrink());
        if (accessibilita.testo.fattore == 1) return pagina;
        // testo piu' grande di quello del sistema, se scelto in Profilo
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: ScalaTesto(mq.textScaler, accessibilita.testo.fattore)),
          child: pagina,
        );
      },
    );
  }
}

/// Esc: chiude il dialogo o il foglio aperto, come fa Flutter da solo, e se
/// non ce n'e' uno chiude la pagina intera tornando a quella sotto.
class _ChiudiIntent extends Intent {
  const _ChiudiIntent();
}

Object? _chiudi(_ChiudiIntent _) {
  final contesto = primaryFocus?.context;
  if (contesto == null) return null;
  // prima dialoghi e fogli, che Flutter chiude da solo con Esc
  final chiuso = Actions.maybeInvoke(contesto, const DismissIntent());
  if (chiuso != null) return chiuso;
  // poi le pagine intere, che Flutter non chiude
  final pagina = ModalRoute.of(contesto);
  if (pagina is PageRoute && !pagina.isFirst) return Navigator.of(contesto).maybePop();
  return null;
}

/// Le scorciatoie di Flutter, con Esc che passa da [_chiudi].
final Map<ShortcutActivator, Intent> _scorciatoie = {
  for (final e in WidgetsApp.defaultShortcuts.entries)
    if (e.key is! SingleActivator || (e.key as SingleActivator).trigger != LogicalKeyboardKey.escape)
      e.key: e.value,
  const SingleActivator(LogicalKeyboardKey.escape): const _ChiudiIntent(),
};
