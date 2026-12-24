/// The mark on the control the keyboard is on.
library;

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The `focus-ring` token: 2 px of the accent, 1 px outside the control.
const BorderSide focusRingSide = BorderSide(
  color: AppPalette.accent,
  width: 2,
  strokeAlign: 2,
);

/// Whether the keyboard (or a PC's mouse and keyboard) is in use. A phone
/// driven by touch shows no ring, not even on an autofocused button.
bool get showsFocusRing =>
    FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

/// [focusRingSide] for a control whose [states] call for it, else null.
BorderSide? focusRing(Set<WidgetState> states) =>
    states.contains(WidgetState.focused) && showsFocusRing
    ? focusRingSide
    : null;
