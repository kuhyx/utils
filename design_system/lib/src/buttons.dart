/// The one button spec: every button in every app is one of these.
///
/// Its variants are Flutter's own widgets, styled by the shared theme:
/// `FilledButton` (the main action), `OutlinedButton` (the other actions),
/// `TextButton` (quiet), `IconButton` (an icon alone) and
/// `FloatingActionButton`. What Flutter lacks, `AppButton.floating` with a
/// tone, is a constructor of `AppButton`. An app never writes its own
/// `styleFrom`: what a theme cannot know (a dangerous action, a control over a
/// photo) is a style of `AppButton`.
/// Every button has the same size (kuhy, 2026-12-25): there is no other one.
library;

import 'package:design_system/src/focus_ring.dart';
import 'package:design_system/src/theme_font.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The one size of a button.
abstract final class AppButtonSize {
  /// Height of every button with a label. Its touch area is [touch] high.
  static const double height = 32;

  /// Touch area of every button, and both sides of an icon button.
  static const double touch = 48;

  /// Space on the left and the right of the label.
  static const double side = 12;

  /// Icon beside a button's label.
  static const double icon = 20;
}

/// What a button means when it is not a plain action.
enum AppButtonTone {
  /// Deletes, stops or cannot be undone.
  danger(AppPalette.danger, AppPalette.onFill),

  /// Accepts, or marks something as right.
  success(AppPalette.success, AppPalette.onFill),

  /// Needs care before it is pressed.
  warning(AppPalette.warning, AppPalette.onFill),

  /// Sits on a photo, a video or the camera, whatever the theme is. Its fill is
  /// dark enough for 7:1 (WCAG 1.4.6) on a white photo too.
  onImage(Color(0xB8000000), AppPalette.textOnDark);

  const AppButtonTone(this.fill, this.onFill);

  /// Background of a filled button.
  final Color fill;

  /// Label and icon on [fill].
  final Color onFill;

  /// Icon of a button without a fill, in the dark theme.
  Color get ink => this == onImage ? onFill : fill;

  /// [ink] in the theme of [brightness].
  Color inkOn(Brightness brightness) => brightness == Brightness.dark
      ? ink
      : switch (this) {
          danger => AppPalette.dangerOnLight,
          success => AppPalette.successOnLight,
          warning => AppPalette.warningOnLight,
          onImage => onFill,
        };
}

/// Adds the button spec to [base].
ThemeData withButtonThemes(ThemeData base) {
  final scheme = base.colorScheme;
  final font = themeFont(base).merge(_label);
  final filled = _button(
    scheme: scheme,
    font: font,
    fill: scheme.primary,
    label: scheme.onPrimary,
  );
  return base.copyWith(
    filledButtonTheme: FilledButtonThemeData(style: filled),
    // Material's raised button has a shadow, which the shadow policy forbids.
    elevatedButtonTheme: ElevatedButtonThemeData(style: filled),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: _button(
        scheme: scheme,
        font: font,
        fill: scheme.surfaceContainer,
        label: scheme.onSurface,
        line: scheme.outline,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: _button(scheme: scheme, font: font, label: scheme.primary),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size.square(AppButtonSize.touch),
        ),
        iconSize: const WidgetStatePropertyAll(AppTextSize.title),
        shape: WidgetStatePropertyAll(_corners),
        side: _side(scheme, null),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      // The one way a FAB takes a side of its own per state.
      shape: WidgetStateOutlinedBorder.resolveWith(
        (states) => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: focusRing(states, scheme) ?? BorderSide.none,
        ),
      ),
      extendedTextStyle: font,
    ),
  );
}

final OutlinedBorder _corners = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(AppRadius.sm),
);

const TextStyle _label = TextStyle(
  fontSize: AppTextSize.label,
  fontWeight: FontWeight.w500,
  height: 1.5,
);

ButtonStyle _button({
  required ColorScheme scheme,
  required TextStyle font,
  required Color label,
  Color? fill,
  Color? line,
}) => ButtonStyle(
  minimumSize: const WidgetStatePropertyAll(Size.square(AppButtonSize.height)),
  padding: const WidgetStatePropertyAll(
    EdgeInsets.symmetric(horizontal: AppButtonSize.side),
  ),
  textStyle: WidgetStatePropertyAll(font),
  backgroundColor: fill == null ? null : faded(fill),
  foregroundColor: faded(label),
  iconColor: faded(label),
  iconSize: const WidgetStatePropertyAll(AppButtonSize.icon),
  side: _side(scheme, line),
  shape: WidgetStatePropertyAll(_corners),
  elevation: const WidgetStatePropertyAll(0),
  // A PC would otherwise draw every button 8 px lower than a phone does.
  visualDensity: VisualDensity.standard,
  tapTargetSize: MaterialTapTargetSize.padded,
);

/// The focus ring, else the button's own [line] if it has one.
WidgetStateProperty<BorderSide?> _side(ColorScheme scheme, Color? line) {
  final own = line == null ? null : faded(line);
  return WidgetStateProperty.resolveWith((states) {
    final color = own?.resolve(states);
    return focusRing(states, scheme) ??
        (color == null ? null : BorderSide(color: color));
  });
}

/// Disabled is the same button at half strength, not a grey of its own.
WidgetStateProperty<Color?> faded(Color color) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? color.withValues(alpha: 0.5)
          : color,
    );
