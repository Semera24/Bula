import 'package:material_ui/material_ui.dart';

/// Bula visual identity in Guangut Software's colours: a shiny blue, a warm
/// yellow and white (D-30). One source for every screen.
abstract final class BulaColors {
  /// Deep shiny blue: app bars, primary buttons, selection.
  static const brand = Color(0xFF0B5FA5);
  static const brandSoft = Color(0xFF3E8ED0);

  /// End of the shine gradient and secondary filled buttons (white text
  /// 4.96:1).
  static const brandButton = Color(0xFF1273BF);

  /// The bright Guangut blue: decoration only (app icon tile, indicators).
  /// White text on it is only 2.85:1, so never put text on it.
  static const brandBright = Color(0xFF1AA3E0);

  /// Guangut yellow: fills, highlights, the selected item, badges. Never
  /// text on white (1.6:1; use [accentInk]); on blue only large bold text
  /// (4.06:1). See docs/brand/GUANGUT_BRAND_GUIDE.md.
  static const accent = Color(0xFFFFC20E);
  static const accentInk = Color(0xFF8A6100);

  /// Errors, late orders, items needing attention.
  static const alert = Color(0xFFD9433B);
  static const canvas = Color(0xFFF4F8FC);
  static const tint = Color(0xFFE4EFFA);
  static const green = Color(0xFF1E8E5A);
  static const blue = Color(0xFF0099C8);
  static const ink = Color(0xFF0E2238);
  static const muted = Color(0xFF5A6B7D);
  static const kitchenBg = Color(0xFF0B1826);
  static const kitchenCard = Color(0xFF15263A);

  /// The "shiny" blue for headers, sidebar, drawer and welcome screen.
  /// White text is at least 4.96:1 on every stop.
  static const shine = LinearGradient(
    colors: [Color(0xFF0A4F8F), brand, brandButton],
    stops: [0, 0.55, 1],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// The app-icon tile: may end on the bright blue (no text on it).
  static const iconShine = LinearGradient(
    colors: [Color(0xFF0A4F8F), brand, brandBright],
    stops: [0, 0.55, 1],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

const _ethiopicFallback = [
  'Noto Sans Ethiopic',
  'Nyala',
  'Ebrima',
  'Abyssinica SIL',
];

ThemeData bulaTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: BulaColors.brand,
    primary: BulaColors.brand,
    secondary: BulaColors.brandBright,
    tertiary: BulaColors.accent,
    error: BulaColors.alert,
    surface: Colors.white,
    brightness: Brightness.light,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final text = base.textTheme
      .apply(
        bodyColor: BulaColors.ink,
        displayColor: BulaColors.ink,
        fontFamilyFallback: _ethiopicFallback,
      )
      .copyWith(
        headlineLarge: base.textTheme.headlineLarge?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          fontFamilyFallback: _ethiopicFallback,
        ),
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
          fontFamilyFallback: _ethiopicFallback,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          fontFamilyFallback: _ethiopicFallback,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
          fontFamilyFallback: _ethiopicFallback,
        ),
      );
  return base.copyWith(
    scaffoldBackgroundColor: BulaColors.canvas,
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: BulaColors.canvas,
      foregroundColor: BulaColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0x14000000)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: BulaColors.brand,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 15,
          fontFamilyFallback: _ethiopicFallback,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: BulaColors.brand,
        minimumSize: const Size(48, 52),
        side: const BorderSide(color: Color(0x33000000)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      side: const BorderSide(color: Color(0x1F000000)),
      backgroundColor: Colors.white,
      selectedColor: BulaColors.brand,
      labelStyle: const TextStyle(fontFamilyFallback: _ethiopicFallback),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0x22000000)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0x22000000)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: BulaColors.accent,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      height: 68,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected)
              ? BulaColors.ink
              : BulaColors.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontFamilyFallback: _ethiopicFallback,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: s.contains(WidgetState.selected)
              ? BulaColors.brand
              : BulaColors.muted,
        ),
      ),
    ),
    drawerTheme: const DrawerThemeData(backgroundColor: Colors.white),
    listTileTheme: const ListTileThemeData(
      selectedColor: BulaColors.brand,
      selectedTileColor: BulaColors.tint,
    ),
    dividerTheme: const DividerThemeData(color: Color(0x14000000), space: 1),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: BulaColors.ink,
    ),
  );
}
