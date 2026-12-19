import 'package:material_ui/material_ui.dart';

/// Bula visual identity: roasted coffee, berbere red, teff gold on an
/// injera-cream ground. One source for every screen.
abstract final class BulaColors {
  static const coffee = Color(0xFF4A2C21);
  static const coffeeSoft = Color(0xFF7A4B37);
  static const berbere = Color(0xFFC8452D);
  static const gold = Color(0xFFE0A43A);
  static const cream = Color(0xFFFBF6EE);
  static const sand = Color(0xFFF1E6D6);
  static const green = Color(0xFF2F7D5B);
  static const blue = Color(0xFF3B6EA8);
  static const ink = Color(0xFF2A1D17);
  static const muted = Color(0xFF8A776C);
  static const kitchenBg = Color(0xFF1B1411);
  static const kitchenCard = Color(0xFF2A201B);
}

const _ethiopicFallback = [
  'Noto Sans Ethiopic',
  'Nyala',
  'Ebrima',
  'Abyssinica SIL',
];

ThemeData bulaTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: BulaColors.coffee,
    primary: BulaColors.coffee,
    secondary: BulaColors.berbere,
    tertiary: BulaColors.gold,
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
    scaffoldBackgroundColor: BulaColors.cream,
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: BulaColors.cream,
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
        backgroundColor: BulaColors.coffee,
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
        foregroundColor: BulaColors.coffee,
        minimumSize: const Size(48, 52),
        side: const BorderSide(color: Color(0x33000000)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      side: const BorderSide(color: Color(0x1F000000)),
      backgroundColor: Colors.white,
      selectedColor: BulaColors.coffee,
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
    dividerTheme: const DividerThemeData(color: Color(0x14000000), space: 1),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: BulaColors.ink,
    ),
  );
}
