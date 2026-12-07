import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'guscio.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('it_IT');
  runApp(const GestioneFondiApp());
}

class GestioneFondiApp extends StatelessWidget {
  const GestioneFondiApp({super.key});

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
      home: const Guscio(),
    );
  }
}
