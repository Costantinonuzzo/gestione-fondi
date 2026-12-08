import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'configurazione.dart';
import 'dati/archivio.dart';
import 'dati/aggiornamenti.dart';
import 'dati/avvisi.dart';
import 'dati/banca.dart';
import 'dati/blocco.dart';
import 'dati/coppia.dart';
import 'dati/lettura_scontrini.dart';
import 'dati/notifiche.dart';
import 'dati/schema.dart';
import 'dati/scontrini.dart';
import 'dati/servizi.dart';
import 'dati/sfondo.dart';
import 'dati/sincronizzazione.dart';
import 'schermate/blocco.dart';
import 'schermate/cancello.dart';
import 'dati/registro.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('it_IT');

  await Supabase.initialize(url: Configurazione.supabaseUrl, publishableKey: Configurazione.supabaseChiave);
  final client = Supabase.instance.client;

  final supporto = kIsWeb ? null : (await getApplicationSupportDirectory()).path;
  if (supporto != null) await Registro.avvia(Directory(supporto));
  // gli errori imprevisti finiscono nel registro (Profilo > Registro degli errori)
  FlutterError.onError = (dettagli) {
    FlutterError.presentError(dettagli);
    Registro.errore('Errore dello schermo', dettagli.exception, dettagli.stack);
  };
  PlatformDispatcher.instance.onError = (errore, pila) {
    Registro.errore('Errore imprevisto', errore, pila);
    return true;
  };
  final percorso = supporto == null ? 'gestione_fondi.db' : p.join(supporto, 'gestione_fondi.db');
  final db = PowerSyncDatabase(schema: schema, path: percorso);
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

  final aggiornamenti = ControlloAggiornamenti(db, FonteVersioniSupabase(client));
  final blocco = GestoreBlocco(db, biometria: kIsWeb ? null : BiometriaDispositivo());
  await blocco.carica();

  runApp(
    Servizi(
      archivio: archivio,
      sinc: sinc,
      promemoria: promemoria,
      avvisi: avvisi,
      banca: banca,
      scontrini: scontrini,
      blocco: blocco,
      aggiornamenti: aggiornamenti,
      lettore: lettoreDelDispositivo(),
      child: const GestioneFondiApp(),
    ),
  );

  avvisi?.avvia();
  // spese personali che le regole della coppia segnano come spese di coppia
  DivisioneAutomatica(archivio).avvia();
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
  const GestioneFondiApp({super.key, this.home = const Cancello()});

  final Widget home;
  static const _seme = Color(0xFF1F6FEB);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gestione Fondi',
      debugShowCheckedModeBanner: false,
      locale: const Locale('it', 'IT'),
      supportedLocales: const [Locale('it', 'IT')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(colorSchemeSeed: _seme, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: _seme, brightness: Brightness.dark),
      home: home,
      // PIN o impronta sopra a tutte le pagine
      builder: (context, child) => CopriBlocco(child: child ?? const SizedBox.shrink()),
    );
  }
}
