/// Content that takes a tap and has no look of a control.
library;

import 'package:design_system/src/focus_ring.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Makes [child] a button without drawing one: a cover, a bar of a chart, a
/// day head, the lines of a title. The keyboard reaches it and a screen reader
/// names it. A thing that should look like a button is a button, and a box
/// that takes a tap is an `AppCard`.
class AppTap extends StatefulWidget {
  /// Creates a tap area as big as [child].
  const AppTap({
    required this.onTap,
    required this.child,
    this.label,
    this.onLongPress,
    this.onSecondaryTap,
    super.key,
  });

  /// What a tap does; null: nothing now. With an [onLongPress] alone, the
  /// tap goes to what is around it: a page that turns, with a held picture.
  final VoidCallback? onTap;

  /// A second action, which must also be reachable without a long press.
  final VoidCallback? onLongPress;

  /// The same for the right button of a mouse.
  final VoidCallback? onSecondaryTap;

  /// What a screen reader says. Null when [child] is text that says it.
  final String? label;

  /// The content.
  final Widget child;

  @override
  State<AppTap> createState() => _AppTapState();
}

class _AppTapState extends State<AppTap> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final hold = widget.onLongPress;
    if (widget.onTap != null || widget.onSecondaryTap != null || hold == null) {
      return _pressed();
    }
    // An InkWell with a long press takes each tap too, so it cannot be used.
    return Semantics(
      label: widget.label,
      child: GestureDetector(
        onLongPress: () {
          Feedback.forLongPress(context).ignore();
          hold();
        },
        child: widget.child,
      ),
    );
  }

  Widget _pressed() => FocusRingBox(
    focused: _focused,
    radius: AppRadius.sm,
    child: Semantics(
      button: true,
      enabled: widget.onTap != null || widget.onLongPress != null,
      label: widget.label,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onSecondaryTap: widget.onSecondaryTap,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: widget.child,
        ),
      ),
    ),
  );
}
