import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Filter only the base tiles. Route colours and labels stay untouched.
Widget mapTile(BuildContext context, Widget tile, Object _) {
  if (!context.isDark) return tile;
  return ColorFiltered(
    colorFilter: const ColorFilter.matrix([
      -.64,
      -.20,
      -.04,
      0,
      237,
      -.18,
      -.65,
      -.05,
      0,
      249,
      -.12,
      -.46,
      -.26,
      0,
      247,
      0,
      0,
      0,
      1,
      0,
    ]),
    child: tile,
  );
}

/// Design tokens ported from the web app's `app-shell.css`.
class AppColors {
  AppColors._();

  // Light
  static const lightInk = Color(0xFF10231F);
  static const lightMuted = Color(0xFF64736F);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurface2 = Color(0xFFF3F6F5);
  static const lightBorder = Color(0xFFDBE5E1);
  static const lightGreen = Color(0xFF008F5B);
  static const lightGreenDark = Color(0xFF006E46);
  static const lightBlue = Color(0xFF0759B8);
  static const lightBlueDark = Color(0xFF064694);

  // Dark
  static const darkInk = Color(0xFFF0F6F4);
  static const darkMuted = Color(0xFFB1C2BC);
  static const darkSurface = Color(0xFF19262F);
  static const darkSurface2 = Color(0xFF0E1715);
  static const darkBorder = Color(0xFF354741);
  static const darkGreen = Color(0xFF20B878);
  static const darkGreenDark = Color(0xFF79E0B0);
  static const darkBlue = Color(0xFF8AC2FF);
  static const darkBlueDark = Color(0xFFABD4FF);

  // Brand accents (shared)
  static const red = Color(0xFFFA2020);
  static const actvRed = Color(0xFFE30613);
  static const orange = Color(0xFFFF9800);
  static const gold = Color(0xFFFFD700);
  static const nightBlue = Color(0xFF002B57);
}

extension AppPalette on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get ink => isDark ? AppColors.darkInk : AppColors.lightInk;
  Color get muted => isDark ? AppColors.darkMuted : AppColors.lightMuted;
  Color get surface => Theme.of(this).colorScheme.surface;
  Color get surface2 => Theme.of(this).scaffoldBackgroundColor;
  Color get border => isDark ? AppColors.darkBorder : AppColors.lightBorder;
  Color get green => isDark ? AppColors.darkGreen : AppColors.lightGreen;
  Color get greenDark =>
      isDark ? AppColors.darkGreenDark : AppColors.lightGreenDark;
  Color get blue => isDark ? AppColors.darkBlue : AppColors.lightBlue;
  Color get blueDark =>
      isDark ? AppColors.darkBlueDark : AppColors.lightBlueDark;
}

class AppTheme {
  static const double radius = 18.0;

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark({bool oled = false}) =>
      _build(Brightness.dark, oled: oled);

  static ThemeData _build(Brightness brightness, {bool oled = false}) {
    final dark = brightness == Brightness.dark;
    final ink = dark ? AppColors.darkInk : AppColors.lightInk;
    final surface = oled
        ? Colors.black
        : dark
        ? AppColors.darkSurface
        : AppColors.lightSurface;
    final surface2 = oled
        ? Colors.black
        : dark
        ? AppColors.darkSurface2
        : AppColors.lightSurface2;
    final border = dark ? AppColors.darkBorder : AppColors.lightBorder;
    final blue = dark ? AppColors.darkBlue : AppColors.lightBlue;
    final muted = dark ? AppColors.darkMuted : AppColors.lightMuted;

    final base = ThemeData(brightness: brightness).textTheme;
    final textTheme = GoogleFonts.interTextTheme(base)
        .apply(bodyColor: ink, displayColor: ink);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: surface2,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: blue,
        onPrimary: Colors.white,
        secondary: dark ? AppColors.darkGreen : AppColors.lightGreen,
        onSecondary: Colors.white,
        error: AppColors.red,
        onError: Colors.white,
        surface: surface,
        onSurface: ink,
        surfaceContainerHighest: surface2,
        outline: border,
      ),
      textTheme: textTheme,
      cardColor: surface,
      dividerColor: border,
      dividerTheme: DividerThemeData(color: border, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: blue, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          foregroundColor: ink,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: TextStyle(color: surface),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: dark ? AppColors.darkGreen : AppColors.lightGreen,
      ),
      listTileTheme: ListTileThemeData(textColor: ink, iconColor: muted),
    );
  }
}
