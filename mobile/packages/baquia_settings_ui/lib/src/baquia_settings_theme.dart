import 'package:material_ui/material_ui.dart';

/// Shared Material 3 theme tokens matching Baquía Alarma GPS (`AppTheme`).
///
/// Use [cardTheme] and [appBarTheme] inside every Baquía app's light/dark/AMOLED
/// [ThemeData] so cards, borders, headers, and spacing feel 100% consistent
/// across Baquía Alarma GPS, Baquía Estacionar, and Baquía Radar.
abstract final class BaquiaSettingsTheme {
  static const double cardRadius = 16.0;
  static const double tileIconRadius = 12.0;
  static const double searchFieldRadius = 14.0;
  static const EdgeInsets pagePadding = EdgeInsets.fromLTRB(16, 16, 16, 36);
  static const Color amoledCardColor = Color(0xFF0E0E0E);

  static AppBarTheme appBarTheme(
    ColorScheme scheme, {
    bool amoledBlack = false,
  }) {
    final bg = amoledBlack && scheme.brightness == Brightness.dark
        ? Colors.black
        : scheme.surface;
    return AppBarTheme(
      centerTitle: false,
      backgroundColor: bg,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
    );
  }

  static CardThemeData cardTheme(
    ColorScheme scheme, {
    bool amoledBlack = false,
    bool highContrast = false,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    return CardThemeData(
      elevation: 0,
      color: amoledBlack && isDark ? amoledCardColor : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cardRadius),
        side: BorderSide(
          color: highContrast ? scheme.outline : scheme.outlineVariant,
          width: highContrast ? 1.4 : 1.0,
        ),
      ),
    );
  }
}
