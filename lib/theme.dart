import 'package:material_ui/material_ui.dart';

class AppTheme {
  AppTheme._();

  static const double borderRadius = 16.0;

  static const ColorScheme _light = ColorScheme.light(
    primary: Color(0xFF1F5FBF),
    primaryContainer: Color(0xFFDAE6FD),
    onPrimaryContainer: Color(0xFF173B70),
    secondary: Color(0xFF526074),
    secondaryContainer: Color(0xFFDCE6F5),
    onSecondaryContainer: Color(0xFF26354A),
    tertiary: Color(0xFF006787),
    tertiaryContainer: Color(0xFFFCEBC4),
    onTertiaryContainer: Color(0xFF4F3A00),
    surface: Color(0xFFF1F5F8),
    onSurface: Color(0xFF1E282D),
    onSurfaceVariant: Color(0xFF4C585E),
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Color(0xFFF7F9FB),
    surfaceContainer: Color(0xFFE9EFF3),
    surfaceContainerHigh: Color(0xFFE2EAEF),
    surfaceContainerHighest: Color(0xFFDAE4EA),
    outline: Color(0xFF6C787E),
    outlineVariant: Color(0xFFD3DCE1),
  );

  static const ColorScheme _dark = ColorScheme.dark(
    primary: Color(0xFF8FB8FF),
    onPrimary: Color(0xFF0A2A57),
    primaryContainer: Color(0xFF1D3F70),
    onPrimaryContainer: Color(0xFFDAE6FD),
    secondary: Color(0xFFB4C4DB),
    onSecondary: Color(0xFF1F2C3E),
    secondaryContainer: Color(0xFF2B3A4E),
    onSecondaryContainer: Color(0xFFD9E5F7),
    tertiary: Color(0xFF7BD1FA),
    tertiaryContainer: Color(0xFF4A3A12),
    onTertiaryContainer: Color(0xFFFBE3AC),
    surface: Color(0xFF0E1417),
    onSurface: Color(0xFFE6ECEF),
    onSurfaceVariant: Color(0xFFB3C0C6),
    surfaceContainerLowest: Color(0xFF1A2226),
    surfaceContainerLow: Color(0xFF161D21),
    surfaceContainer: Color(0xFF20292E),
    surfaceContainerHigh: Color(0xFF283238),
    surfaceContainerHighest: Color(0xFF323D43),
    outline: Color(0xFF8D9AA0),
    outlineVariant: Color(0xFF344046),
  );

  static final ThemeData lightTheme = _theme(_light);
  static final ThemeData darkTheme = _theme(_dark);

  /// For who asks the device for more contrast: no grey text, and clear lines.
  static final ThemeData highContrastLightTheme = _theme(_highContrast(_light));
  static final ThemeData highContrastDarkTheme = _theme(_highContrast(_dark));

  static ColorScheme _highContrast(ColorScheme colors) => colors.copyWith(
    onSurface: _strongest(colors),
    onSurfaceVariant: _strongest(colors),
    outline: _strongest(colors),
    outlineVariant: colors.outline,
  );

  static Color _strongest(ColorScheme colors) =>
      colors.brightness == Brightness.dark ? Colors.white : Colors.black;

  static ThemeData _theme(ColorScheme colors) => ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    // Not transparent: that counts as black, and then the status bar gets white
    // icons in the light theme.
    appBarTheme: AppBarTheme(backgroundColor: colors.surface),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant,
      thickness: 1,
      space: 1,
    ),
  );

  /// The card every section of the dashboard sits on.
  static BoxDecoration card(
    BuildContext context, {
    BorderRadius borderRadius = const BorderRadius.all(
      Radius.circular(AppTheme.borderRadius),
    ),
  }) => BoxDecoration(
    color: Theme.of(context).colorScheme.surfaceContainerLowest,
    borderRadius: borderRadius,
    border: MediaQuery.highContrastOf(context)
        ? Border.all(color: Theme.of(context).colorScheme.outlineVariant)
        : null,
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.04),
        blurRadius: 16,
        offset: const Offset(0, 4),
      ),
    ],
  );
}
