import 'package:material_ui/material_ui.dart';

/// Aspetto dell'app: blu pastello e viola come colori principali, menta,
/// pesca e ambra come secondari; carattere Inter con le cifre tutte della
/// stessa larghezza, così gli importi si allineano.
///
/// I colori del testo restano sempre quelli del tema (contrasto almeno 4,5:1);
/// i toni pastello stanno sugli sfondi: riquadro principale, indicatori,
/// pulsanti tonali.
abstract final class TemaApp {
  static const carattere = 'Inter';

  /// Con [altoContrasto] i testi secondari e i bordi sono piu' marcati: per chi
  /// lo chiede nelle impostazioni del sistema o in Profilo > App.
  static ThemeData chiaro({bool altoContrasto = false}) =>
      _tema(altoContrasto ? _piuContrasto(_schemaChiaro) : _schemaChiaro, ColoriApp.chiaro, altoContrasto);
  static ThemeData scuro({bool altoContrasto = false}) =>
      _tema(altoContrasto ? _piuContrasto(_schemaScuro) : _schemaScuro, ColoriApp.scuro, altoContrasto);

  /// Testo secondario come quello principale, bordi e linee piu' scuri (o piu'
  /// chiari sul tema scuro): il resto del tema resta uguale.
  static ColorScheme _piuContrasto(ColorScheme s) {
    final scuro = s.brightness == Brightness.dark;
    return s.copyWith(
      onSurfaceVariant: s.onSurface,
      outline: scuro ? const Color(0xFFC5C6DA) : const Color(0xFF4B4D63),
      outlineVariant: scuro ? const Color(0xFF7C7E96) : const Color(0xFF8A8CA3),
    );
  }

  static const _schemaChiaro = ColorScheme(
    brightness: Brightness.light,
    // blu che resta leggibile (almeno 4,5:1) anche sui riquadri lilla e sul velo
    primary: Color(0xFF3254B8),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFDCE5FF),
    onPrimaryContainer: Color(0xFF152C6B),
    secondary: Color(0xFF7150C4),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFECE3FF),
    onSecondaryContainer: Color(0xFF2C1863),
    // ambra: "attenzione" (budget quasi finito, scadenze vicine)
    tertiary: Color(0xFF8A5300),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFFFE2BF),
    onTertiaryContainer: Color(0xFF2E1700),
    error: Color(0xFFC0304D),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDADF),
    onErrorContainer: Color(0xFF410010),
    surface: Color(0xFFF6F6FC),
    onSurface: Color(0xFF1B1C2B),
    onSurfaceVariant: Color(0xFF4B4D63),
    surfaceDim: Color(0xFFD8D8E4),
    surfaceBright: Color(0xFFFCFCFF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF1F1F9),
    surfaceContainer: Color(0xFFECECF6),
    surfaceContainerHigh: Color(0xFFE6E6F1),
    surfaceContainerHighest: Color(0xFFE0E0EC),
    outline: Color(0xFF777A92),
    outlineVariant: Color(0xFFCFD0E0),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF2F3042),
    onInverseSurface: Color(0xFFF1F0FA),
    inversePrimary: Color(0xFFA9C1FF),
    surfaceTint: Color(0xFF3254B8),
  );

  static const _schemaScuro = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFA9C1FF),
    onPrimary: Color(0xFF0E2560),
    primaryContainer: Color(0xFF2B3F7E),
    onPrimaryContainer: Color(0xFFDCE5FF),
    secondary: Color(0xFFCDB8FF),
    onSecondary: Color(0xFF2E1866),
    secondaryContainer: Color(0xFF46337F),
    onSecondaryContainer: Color(0xFFECE3FF),
    tertiary: Color(0xFFFFC47A),
    onTertiary: Color(0xFF4A2800),
    tertiaryContainer: Color(0xFF6A3F00),
    onTertiaryContainer: Color(0xFFFFE0B8),
    error: Color(0xFFFFB2BC),
    onError: Color(0xFF67001D),
    errorContainer: Color(0xFF8E1F37),
    onErrorContainer: Color(0xFFFFDADF),
    surface: Color(0xFF111320),
    onSurface: Color(0xFFE4E4F2),
    onSurfaceVariant: Color(0xFFC5C6DA),
    surfaceDim: Color(0xFF111320),
    surfaceBright: Color(0xFF373A4C),
    surfaceContainerLowest: Color(0xFF0C0E19),
    surfaceContainerLow: Color(0xFF171928),
    surfaceContainer: Color(0xFF1C1E2C),
    surfaceContainerHigh: Color(0xFF262838),
    surfaceContainerHighest: Color(0xFF313344),
    outline: Color(0xFF8F91A8),
    outlineVariant: Color(0xFF3C3E52),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFE4E4F2),
    onInverseSurface: Color(0xFF2E3040),
    inversePrimary: Color(0xFF3D63C9),
    surfaceTint: Color(0xFFA9C1FF),
  );

  static TextTheme _testi(TextTheme t) {
    // cifre a larghezza fissa ovunque: importi e date in colonna
    const cifre = [FontFeature.tabularFigures()];
    TextStyle? s(TextStyle? x, {FontWeight? peso, double? spaziatura}) =>
        x?.copyWith(fontWeight: peso, letterSpacing: spaziatura, fontFeatures: cifre);
    return t.copyWith(
      displayLarge: s(t.displayLarge, peso: FontWeight.w700, spaziatura: -1),
      displayMedium: s(t.displayMedium, peso: FontWeight.w700, spaziatura: -0.8),
      displaySmall: s(t.displaySmall, peso: FontWeight.w700, spaziatura: -0.6),
      headlineLarge: s(t.headlineLarge, peso: FontWeight.w700, spaziatura: -0.5),
      headlineMedium: s(t.headlineMedium, peso: FontWeight.w700, spaziatura: -0.4),
      headlineSmall: s(t.headlineSmall, peso: FontWeight.w600, spaziatura: -0.3),
      titleLarge: s(t.titleLarge, peso: FontWeight.w600, spaziatura: -0.2),
      titleMedium: s(t.titleMedium, peso: FontWeight.w600, spaziatura: -0.1),
      titleSmall: s(t.titleSmall, peso: FontWeight.w600),
      bodyLarge: s(t.bodyLarge, spaziatura: 0),
      bodyMedium: s(t.bodyMedium, spaziatura: 0),
      bodySmall: s(t.bodySmall, spaziatura: 0),
      labelLarge: s(t.labelLarge, peso: FontWeight.w600),
      labelMedium: s(t.labelMedium, peso: FontWeight.w500),
      labelSmall: s(t.labelSmall, peso: FontWeight.w500),
    );
  }

  static ThemeData _tema(ColorScheme s, ColoriApp colori, bool altoContrasto) {
    final scuro = s.brightness == Brightness.dark;
    final base = ThemeData(colorScheme: s, fontFamily: carattere, useMaterial3: true);
    final testi = _testi(base.textTheme);
    final bordoScheda = altoContrasto
        ? s.outlineVariant
        : s.outlineVariant.withValues(alpha: scuro ? 0.7 : 0.75);
    final angoli = BorderRadius.circular(20);
    final campo = BorderRadius.circular(14);
    // le schede risaltano sullo sfondo: bianche su lilla chiaro, grigio-blu sul blu notte
    final fondoScheda = scuro ? s.surfaceContainer : s.surfaceContainerLowest;
    WidgetStateProperty<T> perStato<T>(T selezionato, T normale) =>
        WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? selezionato : normale);

    return base.copyWith(
      textTheme: testi,
      extensions: [colori],
      scaffoldBackgroundColor: s.surface,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarThemeData(
        // piatta sullo sfondo, con una leggera tinta quando il contenuto le scorre sotto
        backgroundColor: WidgetStateColor.resolveWith(
          (st) => st.contains(WidgetState.scrolledUnder) ? s.surfaceContainer : s.surface,
        ),
        foregroundColor: s.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: testi.titleLarge?.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: s.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: fondoScheda,
        surfaceTintColor: Colors.transparent,
        margin: const EdgeInsets.symmetric(vertical: 5),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: angoli,
          side: BorderSide(color: bordoScheda),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: s.onSurfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: angoli),
        titleTextStyle: testi.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: s.onSurface),
        subtitleTextStyle: testi.bodyMedium?.copyWith(color: s.onSurfaceVariant),
      ),
      expansionTileTheme: const ExpansionTileThemeData(shape: Border(), collapsedShape: Border()),
      dividerTheme: DividerThemeData(color: s.outlineVariant.withValues(alpha: 0.6), thickness: 1),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: fondoScheda,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 70,
        indicatorColor: s.secondaryContainer,
        indicatorShape: const StadiumBorder(),
        iconTheme: perStato(
          IconThemeData(color: s.onSecondaryContainer, size: 24),
          IconThemeData(color: s.onSurfaceVariant, size: 24),
        ),
        labelTextStyle: perStato(
          testi.labelMedium!.copyWith(fontWeight: FontWeight.w700, color: s.onSurface),
          testi.labelMedium!.copyWith(color: s.onSurfaceVariant),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: fondoScheda,
        indicatorColor: s.secondaryContainer,
        indicatorShape: const StadiumBorder(),
        useIndicator: true,
        selectedIconTheme: IconThemeData(color: s.onSecondaryContainer),
        unselectedIconTheme: IconThemeData(color: s.onSurfaceVariant),
        selectedLabelTextStyle: testi.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: s.onSurface),
        unselectedLabelTextStyle: testi.labelLarge?.copyWith(
          fontWeight: FontWeight.w500,
          color: s.onSurfaceVariant,
        ),
      ),
      // la traccia delle barre (budget, viaggi, obiettivi) resta neutra: con il viola
      // del tema scuro una barra a zero sembrava piena
      progressIndicatorTheme: ProgressIndicatorThemeData(linearTrackColor: s.surfaceContainerHighest),
      tabBarTheme: TabBarThemeData(
        // scheda scelta come pillola viola pastello
        indicator: BoxDecoration(color: s.secondaryContainer, borderRadius: BorderRadius.circular(99)),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: s.onSecondaryContainer,
        unselectedLabelColor: s.onSurfaceVariant,
        labelStyle: testi.labelLarge?.copyWith(fontSize: 14),
        unselectedLabelStyle: testi.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
        labelPadding: const EdgeInsets.symmetric(horizontal: 16),
        splashBorderRadius: BorderRadius.circular(99),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        // le note sotto i campi vanno a capo invece di essere tagliate
        helperMaxLines: 3,
        filled: true,
        fillColor: scuro ? s.surfaceContainerHigh : s.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: campo,
          borderSide: BorderSide(color: bordoScheda),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: campo,
          borderSide: BorderSide(color: bordoScheda),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: campo,
          borderSide: BorderSide(color: bordoScheda.withValues(alpha: 0.4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: campo,
          borderSide: BorderSide(color: s.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: campo,
          borderSide: BorderSide(color: s.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: campo,
          borderSide: BorderSide(color: s.error, width: 2),
        ),
      ),
      searchBarTheme: SearchBarThemeData(
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(fondoScheda),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        side: WidgetStatePropertyAll(BorderSide(color: bordoScheda)),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          textStyle: testi.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          textStyle: testi.labelLarge,
          side: BorderSide(color: s.outline.withValues(alpha: 0.6)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: testi.labelLarge)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: s.primary,
        foregroundColor: s.onPrimary,
        elevation: 2,
        focusElevation: 3,
        hoverElevation: 4,
        highlightElevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        extendedTextStyle: testi.labelLarge?.copyWith(fontSize: 15),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        labelStyle: testi.labelLarge?.copyWith(fontWeight: FontWeight.w500, color: s.onSurfaceVariant),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStatePropertyAll(testi.labelLarge),
          side: WidgetStatePropertyAll(BorderSide(color: bordoScheda)),
          backgroundColor: perStato(s.secondaryContainer, fondoScheda),
          foregroundColor: perStato(s.onSecondaryContainer, s.onSurfaceVariant),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: fondoScheda,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: testi.headlineSmall?.copyWith(fontSize: 22, color: s.onSurface),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: fondoScheda,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: fondoScheda,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: fondoScheda,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: bordoScheda),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: s.inverseSurface, borderRadius: BorderRadius.circular(8)),
        textStyle: testi.bodySmall?.copyWith(color: s.onInverseSurface),
      ),
    );
  }
}

/// Colori dell'app che il tema di Material non prevede.
@immutable
class ColoriApp extends ThemeExtension<ColoriApp> {
  const ColoriApp({
    required this.positivo,
    required this.gradiente,
    required this.testoSuGradiente,
    required this.velo,
    required this.accenti,
  });

  /// Menta: obiettivo raggiunto, tutto in regola.
  final Color positivo;

  /// Sfondo del riquadro principale: dal blu pastello al viola pastello.
  final List<Color> gradiente;
  final Color testoSuGradiente;

  /// Riquadri chiari sopra il gradiente.
  final Color velo;

  /// Colori delle icone di moduli e scorciatoie (blu, viola, menta, pesca, rosa, ambra).
  final List<Color> accenti;

  Color get blu => accenti[0];
  Color get viola => accenti[1];
  Color get menta => accenti[2];
  Color get pesca => accenti[3];
  Color get rosa => accenti[4];
  Color get ambra => accenti[5];

  static const chiaro = ColoriApp(
    positivo: Color(0xFF1B7A62),
    gradiente: [Color(0xFFD3E0FF), Color(0xFFE2DAFF), Color(0xFFEBDDFF)],
    testoSuGradiente: Color(0xFF1B1C2B),
    velo: Color(0x99FFFFFF),
    accenti: [
      Color(0xFF3254B8),
      Color(0xFF7150C4),
      Color(0xFF1B7A62),
      Color(0xFFB4532A),
      Color(0xFFB03A78),
      Color(0xFF8A5300),
    ],
  );

  static const scuro = ColoriApp(
    positivo: Color(0xFF7FDBBF),
    gradiente: [Color(0xFF26386F), Color(0xFF35307A), Color(0xFF44317C)],
    testoSuGradiente: Color(0xFFEEF1FF),
    velo: Color(0x1FFFFFFF),
    accenti: [
      Color(0xFFA9C1FF),
      Color(0xFFCDB8FF),
      Color(0xFF7FDBBF),
      Color(0xFFFFB596),
      Color(0xFFFFB0D8),
      Color(0xFFFFC47A),
    ],
  );

  static ColoriApp of(BuildContext context) =>
      Theme.of(context).extension<ColoriApp>() ??
      (Theme.of(context).brightness == Brightness.dark ? scuro : chiaro);

  @override
  ColoriApp copyWith({
    Color? positivo,
    List<Color>? gradiente,
    Color? testoSuGradiente,
    Color? velo,
    List<Color>? accenti,
  }) => ColoriApp(
    positivo: positivo ?? this.positivo,
    gradiente: gradiente ?? this.gradiente,
    testoSuGradiente: testoSuGradiente ?? this.testoSuGradiente,
    velo: velo ?? this.velo,
    accenti: accenti ?? this.accenti,
  );

  @override
  ColoriApp lerp(ColoriApp? other, double t) {
    if (other == null) return this;
    List<Color> l(List<Color> a, List<Color> b) => [
      for (var i = 0; i < a.length && i < b.length; i++) Color.lerp(a[i], b[i], t)!,
    ];
    return ColoriApp(
      positivo: Color.lerp(positivo, other.positivo, t)!,
      gradiente: l(gradiente, other.gradiente),
      testoSuGradiente: Color.lerp(testoSuGradiente, other.testoSuGradiente, t)!,
      velo: Color.lerp(velo, other.velo, t)!,
      accenti: l(accenti, other.accenti),
    );
  }
}
