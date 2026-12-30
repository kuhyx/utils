/// The shared component layer for kuhy's Flutter apps.
///
/// `~/src/utils/unified-design-system/` froze the *token* layer as prose — one
/// palette, one spacing scale, one type scale — but shipped no importable
/// code, so every repo transcribed the table by hand and drifted. This
/// package is that same token set as Dart, plus the handful of widgets and
/// helpers that had each been reimplemented in three or more repos.
///
/// The tokens live *here*, not in a doc: a consumer that imports this package
/// cannot silently fall off the palette, because there is nothing local left
/// to edit.
library;

export 'src/app_banner.dart';
export 'src/app_bubble.dart';
export 'src/app_button.dart';
export 'src/app_card.dart';
export 'src/app_day_cell.dart';
export 'src/app_demo.dart' hide AppDemoPainter;
export 'src/app_key.dart';
export 'src/app_marks.dart';
export 'src/app_menu_field.dart';
export 'src/app_photo.dart';
export 'src/app_pill.dart';
export 'src/app_places.dart';
export 'src/app_progress.dart';
export 'src/app_slider.dart';
export 'src/app_surfaces.dart';
export 'src/app_tap.dart';
export 'src/app_tip.dart';
export 'src/buttons.dart' hide faded, withButtonThemes;
export 'src/components.dart';
export 'src/confirm.dart';
export 'src/empty_state.dart';
export 'src/feedback.dart';
export 'src/fit_grid.dart';
export 'src/logo.dart';
export 'src/section_header.dart';
export 'src/smooth_web.dart' show drawSmoothly;
export 'src/status_colors.dart';
export 'src/theme.dart';
export 'src/tokens.dart';
