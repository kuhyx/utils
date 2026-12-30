/// The whole component spec in one call.
library;

import 'package:design_system/src/bar_themes.dart';
import 'package:design_system/src/buttons.dart';
import 'package:design_system/src/selection_themes.dart';
import 'package:design_system/src/smooth_web.dart';
import 'package:design_system/src/surface_themes.dart';
import 'package:material_ui/material_ui.dart';

/// Gives every Material component in [base] its one look.
///
/// `buildLightTheme` and `buildDarkTheme` already do this. Only an app whose
/// colours are not the shared palette (a client's brand) calls it itself.
ThemeData withAppComponents(ThemeData base) => withBarThemes(
  withSurfaceThemes(
    withSelectionThemes(withButtonThemes(base)),
    onCpu: drawSmoothly(),
  ),
);
