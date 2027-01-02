/// What a colour says: the tone of a dot, a quote, a day or an icon.
library;

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// What a colour says about the thing it is on. Words or an icon say it too:
/// not everyone reads colour alone.
///
/// A status is an `AppDot` in its tone, or an `Icon` in [iconColor], with
/// plain words beside it. A count, a type or a date is plain text.
enum AppTone {
  /// A plain fact: a count, a type, a date.
  neutral(null),

  /// Being worked on, or new.
  info(AppPalette.info),

  /// Done or healthy.
  success(AppPalette.success),

  /// Needs attention soon.
  warning(AppPalette.warning),

  /// Failed or overdue.
  danger(AppPalette.danger);

  const AppTone(this.color);

  /// The colour in the dark theme; null: no colour of its own.
  final Color? color;

  /// [color] in the theme of [scheme].
  Color? on(ColorScheme scheme) => scheme.brightness == Brightness.dark
      ? color
      : switch (this) {
          neutral => null,
          info => AppPalette.accentTextOnLight,
          success => AppPalette.successOnLight,
          warning => AppPalette.warningOnLight,
          danger => AppPalette.dangerOnLight,
        };

  /// The colour of an icon in this tone.
  Color iconColor(ColorScheme scheme) => on(scheme) ?? scheme.onSurfaceVariant;
}
