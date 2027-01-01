/// The mark on the control the keyboard is on.
library;

import 'package:material_ui/material_ui.dart';

/// The `focus-ring` token: 2 px of the accent, 1 px outside the control.
BorderSide focusRingSide(ColorScheme scheme) =>
    BorderSide(color: scheme.primary, width: 2, strokeAlign: 2);

/// Whether the keyboard (or a PC's mouse and keyboard) is in use. A phone
/// driven by touch shows no ring, not even on an autofocused button.
bool get showsFocusRing =>
    FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

/// [focusRingSide] for a control whose [states] call for it, else null.
BorderSide? focusRing(Set<WidgetState> states, ColorScheme scheme) =>
    states.contains(WidgetState.focused) && showsFocusRing
    ? focusRingSide(scheme)
    : null;

/// Draws [focusRingSide] around [child] while [focused], outside its own edge.
class FocusRingBox extends StatelessWidget {
  /// Creates the box around a control with corners of [radius].
  const FocusRingBox({
    required this.focused,
    required this.radius,
    required this.child,
    super.key,
  });

  /// Whether the keyboard is on the control.
  final bool focused;

  /// The corners of the control.
  final double radius;

  /// The control.
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: ShapeDecoration(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: focused && showsFocusRing
            ? focusRingSide(Theme.of(context).colorScheme)
            : BorderSide.none,
      ),
    ),
    child: child,
  );
}
