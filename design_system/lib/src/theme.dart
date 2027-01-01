/// The shared `ThemeData` builders.
///
/// Built from explicit `ColorScheme`s, never `ColorScheme.fromSeed`: the
/// shared palette is hand-picked to hit specific contrast ratios, and a seeded
/// scheme silently replaces those values with algorithmically derived ones.
library;

import 'package:design_system/src/components.dart';
import 'package:design_system/src/status_colors.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the shared light [ThemeData].
ThemeData buildLightTheme() {
  const colorScheme = ColorScheme.light(
    surface: AppPalette.paper,
    surfaceContainerLow: AppPalette.paperRaised,
    surfaceContainer: AppPalette.paperRaised,
    surfaceContainerHigh: AppPalette.paperRaised,
    surfaceContainerHighest: AppPalette.paperRaised,
    onSurface: AppPalette.textOnLight,
    onSurfaceVariant: AppPalette.mutedOnLight,
    outline: AppPalette.controlLineLight,
    outlineVariant: AppPalette.lineLight,
    primary: AppPalette.accentTextOnLight,
    // Deep fills, so paper on them: 7:1 (WCAG 2.2 AAA).
    onPrimary: AppPalette.onFillLight,
    // secondary/tertiary — the palette has one accent, so both mirror
    // primary. The container roles are what Material draws picked things with
    // (a date, a segment): the accent fill, like everything else that is on.
    secondary: AppPalette.accentTextOnLight,
    onSecondary: AppPalette.onFillLight,
    secondaryContainer: AppPalette.accentTextOnLight,
    onSecondaryContainer: AppPalette.onFillLight,
    tertiary: AppPalette.accentTextOnLight,
    onTertiary: AppPalette.onFillLight,
    tertiaryContainer: AppPalette.accentTextOnLight,
    onTertiaryContainer: AppPalette.onFillLight,
    error: AppPalette.dangerOnLight,
    onError: AppPalette.onFillLight,
  );
  return _buildTheme(colorScheme);
}

/// Builds the shared dark [ThemeData].
ThemeData buildDarkTheme() {
  const colorScheme = ColorScheme.dark(
    surface: AppPalette.ink,
    surfaceContainerHighest: AppPalette.inkRaised2,
    surfaceContainerHigh: AppPalette.inkRaised1,
    surfaceContainer: AppPalette.inkRaised1,
    surfaceContainerLow: AppPalette.inkRaised1,
    onSurface: AppPalette.textOnDark,
    onSurfaceVariant: AppPalette.mutedOnDark,
    outline: AppPalette.controlLineDark,
    outlineVariant: AppPalette.lineDark,
    primary: AppPalette.accent,
    onPrimary: AppPalette.onFill,
    secondary: AppPalette.accent,
    onSecondary: AppPalette.onFill,
    secondaryContainer: AppPalette.accent,
    onSecondaryContainer: AppPalette.onFill,
    tertiary: AppPalette.accent,
    onTertiary: AppPalette.onFill,
    tertiaryContainer: AppPalette.accent,
    onTertiaryContainer: AppPalette.onFill,
    error: AppPalette.danger,
    onError: AppPalette.onFill,
  );
  return _buildTheme(colorScheme);
}

ThemeData _buildTheme(ColorScheme colorScheme) {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    // Material's own choice is smaller on a PC: a chip of 28 px and not 32.
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    scaffoldBackgroundColor: colorScheme.surface,
    extensions: [
      if (colorScheme.brightness == Brightness.dark)
        const AppStatusColors.standard()
      else
        const AppStatusColors.onLight(),
    ],
    textTheme: const TextTheme(
      bodyLarge: TextStyle(fontSize: AppTextSize.body),
      bodyMedium: TextStyle(fontSize: AppTextSize.body),
      titleLarge: TextStyle(fontSize: AppTextSize.title),
      titleMedium: TextStyle(fontSize: AppTextSize.subtitle),
      labelMedium: TextStyle(fontSize: AppTextSize.label),
      labelSmall: TextStyle(fontSize: AppTextSize.caption),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colorScheme.surfaceContainerHighest,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        borderSide: BorderSide(color: colorScheme.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        borderSide: BorderSide(color: colorScheme.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        borderSide: BorderSide(color: colorScheme.primary, width: 2),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        borderSide: BorderSide(
          color: colorScheme.outline.withValues(alpha: 0.5),
        ),
      ),
      // 48 px: a 24 px line of text and 12 above and below it, on a PC too.
      contentPadding: const EdgeInsets.all(AppSpacing.md - AppSpacing.xs),
      visualDensity: VisualDensity.standard,
      labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
    ),
    dividerTheme: DividerThemeData(
      color: colorScheme.outlineVariant,
      thickness: 1,
      space: AppSpacing.md,
    ),
  );
  return withAppComponents(base);
}
