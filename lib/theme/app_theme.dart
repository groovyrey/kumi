import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  AppColors._();

  // ── Light theme base values ───────────────────────────────────────
  static const _lBackground = Color(0xFFF6F4EF); // warm bone
  static const _lSurface = Color(0xFFFFFFFF);
  static const _lOnSurface = Color(0xFF2A2B2E); // off-black charcoal
  static const _lOnSurfaceVar = Color(0xFF77767C); // muted gray
  static const _lOutline = Color(0xFFE6E4DE); // ultra-light warm gray
  static const _lCardBorder = Color(0xFFE6E4DE);
  static const _lError = Color(0xFF9F2F2D);
  static const _lSurfaceVar = Color(0xFFF0EEE9);

  // ── Dark theme base values (cinema black, pill chips) ────────────
  static const _dBckground = Color(0xFF0A0A0B); // near black canvas
  static const _dSurface = Color(0xFF151517); // raised card surface
  static const _dOnSurface = Color(0xFFF4F4F5); // near-white
  static const _dOnSurfaceVar = Color(0xFF9A9AA1); // quiet gray
  static const _dOutline = Color(0xFF262629);
  static const _dCardBorder = Color(0xFF232326);
  static const _dError = Color(0xFFE58B89);
  static const _dSurfaceVar = Color(0xFF232326); // chip fill

  /// Rating star yellow, shared by both themes.
  static const star = Color(0xFFF5C518);

  // ── Runtime brightness + accent flags ─────────────────────────────
  static bool _isDark = false;
  static AccentOption _accent = AccentOption.crimson;

  static void setThemeBrightness(Brightness b) =>
      _isDark = b == Brightness.dark;

  static void setAccent(AccentOption option) => _accent = option;

  // ── Theme-aware getters ────────────────────────────────────────────
  static Color get background => _isDark ? _dBckground : _lBackground;
  static Color get surface => _isDark ? _dSurface : _lSurface;
  static Color get onSurface => _isDark ? _dOnSurface : _lOnSurface;
  static Color get onSurfaceVariant => _isDark ? _dOnSurfaceVar : _lOnSurfaceVar;
  static Color get outline => _isDark ? _dOutline : _lOutline;
  static Color get cardBorder => _isDark ? _dCardBorder : _lCardBorder;
  static Color get error => _isDark ? _dError : _lError;
  static Color get surfaceVariant => _isDark ? _dSurfaceVar : _lSurfaceVar;
  static Color get accent => _palette.accent;
  static Color get accentSoft => _palette.soft;
  static Color get onAccent => _palette.onAccent;

  static AppAccent get _palette => _isDark ? _accent.dark : _accent.light;
}

/// Radius scale used by the flat, web-style components.
class AppRadius {
  AppRadius._();

  static const double card = 16;
  static const double control = 12;
  static const double field = 10;
}

/// A coherent accent family for one theme mode: the accent itself, its soft
/// tint for containers, and the foreground color that stays readable on it.
class AppAccent {
  const AppAccent({
    required this.accent,
    required this.soft,
    required this.onAccent,
  });

  final Color accent;
  final Color soft;
  final Color onAccent;
}

/// User-selectable accent colors, each defined for light and dark mode.
enum AccentOption {
  crimson(
    'Crimson',
    light: AppAccent(
      accent: Color(0xFFC1121F),
      soft: Color(0xFFFBE7E8),
      onAccent: Color(0xFFFFFFFF),
    ),
    dark: AppAccent(
      accent: Color(0xFFE50914),
      soft: Color(0xFF331013),
      onAccent: Color(0xFFFFFFFF),
    ),
  ),
  ocean(
    'Ocean',
    light: AppAccent(
      accent: Color(0xFF1F6C9F),
      soft: Color(0xFFE1F3FE),
      onAccent: Color(0xFFFFFFFF),
    ),
    dark: AppAccent(
      accent: Color(0xFF85C1E9),
      soft: Color(0xFF1B2A33),
      onAccent: Color(0xFF00141F),
    ),
  ),
  sage(
    'Sage',
    light: AppAccent(
      accent: Color(0xFF4A7B62),
      soft: Color(0xFFE3F0E6),
      onAccent: Color(0xFFFFFFFF),
    ),
    dark: AppAccent(
      accent: Color(0xFF9FC9AE),
      soft: Color(0xFF202E28),
      onAccent: Color(0xFF08150E),
    ),
  ),
  amber(
    'Amber',
    light: AppAccent(
      accent: Color(0xFF9A6A2F),
      soft: Color(0xFFF6E9D7),
      onAccent: Color(0xFFFFFFFF),
    ),
    dark: AppAccent(
      accent: Color(0xFFE3B578),
      soft: Color(0xFF33291C),
      onAccent: Color(0xFF201503),
    ),
  ),
  wine(
    'Wine',
    light: AppAccent(
      accent: Color(0xFF8C2F39),
      soft: Color(0xFFF6E0E3),
      onAccent: Color(0xFFFFFFFF),
    ),
    dark: AppAccent(
      accent: Color(0xFFE08A94),
      soft: Color(0xFF331B1E),
      onAccent: Color(0xFF20060A),
    ),
  ),
  violet(
    'Violet',
    light: AppAccent(
      accent: Color(0xFF5B5BA6),
      soft: Color(0xFFE7E6F6),
      onAccent: Color(0xFFFFFFFF),
    ),
    dark: AppAccent(
      accent: Color(0xFFABAAE0),
      soft: Color(0xFF23233A),
      onAccent: Color(0xFF0E0E1F),
    ),
  ),
  teal(
    'Teal',
    light: AppAccent(
      accent: Color(0xFF1E7F78),
      soft: Color(0xFFDEF0EC),
      onAccent: Color(0xFFFFFFFF),
    ),
    dark: AppAccent(
      accent: Color(0xFF7FC9C0),
      soft: Color(0xFF16302C),
      onAccent: Color(0xFF04221E),
    ),
  );

  const AccentOption(this.label, {required this.light, required this.dark});

  final String label;
  final AppAccent light;
  final AppAccent dark;
}

// ── Theme builders ──────────────────────────────────────────────────

/// Component-level styling shared by both themes: pill inputs and chips,
/// flat transparent bars, stadium buttons, rounded sheets and dialogs.
ThemeData _withComponents(ThemeData base) {
  final onSurface = AppColors.onSurface;
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(999),
    borderSide: BorderSide.none,
  );
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: onSurface,
        fontWeight: FontWeight.w700,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceVariant,
      hintStyle: TextStyle(color: AppColors.onSurfaceVariant),
      prefixIconColor: AppColors.onSurfaceVariant,
      suffixIconColor: AppColors.onSurfaceVariant,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: outline,
      enabledBorder: outline,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide(color: onSurface.withValues(alpha: 0.25)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: AppColors.surfaceVariant,
      selectedColor: AppColors.accentSoft,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: base.textTheme.labelMedium?.copyWith(
        color: onSurface,
      ),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor:
          const WidgetStatePropertyAll(Colors.transparent),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.accent
            : AppColors.surfaceVariant,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: onSurface,
        shape: const StadiumBorder(),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: AppColors.cardBorder,
      thickness: 1,
      space: 1,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: onSurface,
      linearTrackColor: AppColors.surfaceVariant,
      circularTrackColor: AppColors.surfaceVariant,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.onSurface,
      contentTextStyle: TextStyle(color: AppColors.background),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
    ),
  );
}

ThemeData buildAppTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: ColorScheme.light(
      primary: AppColors.accent,
      onPrimary: AppColors.onAccent,
      primaryContainer: AppColors.accentSoft,
      onPrimaryContainer: AppColors.accent,
      secondary: AppColors.accent,
      onSecondary: AppColors.onAccent,
      secondaryContainer: AppColors.accentSoft,
      onSecondaryContainer: AppColors.accent,
      surface: AppColors._lSurface,
      surfaceContainerHighest: AppColors._lSurfaceVar,
      error: AppColors._lError,
      onSurface: AppColors._lOnSurface,
      onSurfaceVariant: AppColors._lOnSurfaceVar,
      outline: AppColors._lOutline,
      onError: AppColors._lSurface,
    ),
    scaffoldBackgroundColor: AppColors._lBackground,
    dividerColor: AppColors._lOutline,
    splashFactory: InkRipple.splashFactory,
  );

  return _withComponents(
    base.copyWith(
      textTheme: buildAppTextTheme(base.textTheme),
    ),
  );
}

ThemeData buildDarkTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.dark(
      primary: AppColors.accent,
      onPrimary: AppColors.onAccent,
      primaryContainer: AppColors.accentSoft,
      onPrimaryContainer: AppColors.accent,
      secondary: AppColors.accent,
      onSecondary: AppColors.onAccent,
      secondaryContainer: AppColors.accentSoft,
      onSecondaryContainer: AppColors.accent,
      surface: AppColors._dSurface,
      surfaceContainerHighest: AppColors._dSurfaceVar,
      error: AppColors._dError,
      onSurface: AppColors._dOnSurface,
      onSurfaceVariant: AppColors._dOnSurfaceVar,
      outline: AppColors._dOutline,
      onError: AppColors._dSurface,
    ),
    scaffoldBackgroundColor: AppColors._dBckground,
    dividerColor: AppColors._dOutline,
    splashFactory: InkRipple.splashFactory,
  );

  return _withComponents(
    base.copyWith(
      textTheme: buildAppTextTheme(base.textTheme),
    ),
  );
}

TextTheme buildAppTextTheme(TextTheme base) {
  final sans = GoogleFonts.instrumentSansTextTheme(base);

  return sans.copyWith(
    displayLarge: sans.displayLarge?.copyWith(
      fontSize: 40,
      fontWeight: FontWeight.w800,
      height: 1.02,
      letterSpacing: -0.02,
    ),
    displayMedium: sans.displayMedium?.copyWith(
      fontSize: 32,
      fontWeight: FontWeight.w700,
      height: 1.05,
      letterSpacing: -0.02,
    ),
    headlineMedium: sans.headlineMedium?.copyWith(
      fontSize: 23,
      fontWeight: FontWeight.w700,
      height: 1.1,
      letterSpacing: -0.01,
    ),
    titleLarge: sans.titleLarge?.copyWith(
      fontSize: 19,
      fontWeight: FontWeight.w700,
      height: 1.2,
      letterSpacing: -0.01,
    ),
    bodyLarge: sans.bodyLarge?.copyWith(
      fontSize: 16,
      height: 1.65,
      fontWeight: FontWeight.w400,
    ),
    bodyMedium: sans.bodyMedium?.copyWith(
      fontSize: 14,
      height: 1.6,
      fontWeight: FontWeight.w400,
      color: AppColors.onSurfaceVariant,
    ),
    labelSmall: sans.labelSmall?.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.4,
      color: AppColors.onSurfaceVariant,
    ),
    labelMedium: sans.labelMedium?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.2,
    ),
    labelLarge: sans.labelLarge?.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w600,
    ),
    titleMedium: sans.titleMedium?.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      height: 1.3,
    ),
    headlineSmall: sans.headlineSmall?.copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      height: 1.15,
      letterSpacing: -0.01,
    ),
    bodySmall: sans.bodySmall?.copyWith(
      fontSize: 12,
      height: 1.4,
      color: AppColors.onSurfaceVariant,
    ),
  );
}

// ── Context helpers ─────────────────────────────────────────────────

extension AppThemeX on BuildContext {
  Color get appSurface => AppColors.surface;
  Color get appBackground => AppColors.background;
  Color get appOnSurface => AppColors.onSurface;
  Color get appOnSurfaceVariant => AppColors.onSurfaceVariant;
  Color get appSurfaceVariant => AppColors.surfaceVariant;
  Color get appAccent => AppColors.accent;
  Color get appAccentSoft => AppColors.accentSoft;
  Color get appOnAccent => AppColors.onAccent;
  TextTheme get appTextTheme => Theme.of(this).textTheme;
}
