/// The font that every component theme writes its text in.
library;

import 'package:material_ui/material_ui.dart';

/// A style with only the font of [base].
///
/// Material takes most component text styles as they are, without merging them
/// into its own. One that names no font is drawn in the platform's default:
/// another font than the page on a PC, and boxes in a widget test.
TextStyle themeFont(ThemeData base) {
  final body = base.textTheme.bodyMedium;
  return TextStyle(
    fontFamily: body?.fontFamily,
    fontFamilyFallback: body?.fontFamilyFallback,
  );
}
