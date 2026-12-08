import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'configurazione.dart';
import 'dati/archivio.dart';
import 'dati/schema.dart';
import 'dati/servizi.dart';
import 'dati/sincronizzazione.dart';
import 'schermate/cancello.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('it_IT');

  await Supabase.initialize(
    url: Configurazione.supabaseUrl,
    publishableKey: Configurazione.supabaseChiave,
  );
  final client = Supabase.instance.client;

  final percorso = kIsWeb
      ? 'gestione_fondi.db'
      : p.join((await getApplicationSupportDirectory()).path, 'gestione_fondi.db');
  final db = PowerSyncDatabase(schema: schema, path: percorso);
  await db.initialize();

  final sinc = Sincronizzazione(db, client);
  final archivio = Archivio(db, utenteId: () => sinc.utenteId);

  runApp(Servizi(archivio: archivio, sinc: sinc, child: const GestioneFondiApp()));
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
    );
  }
}
