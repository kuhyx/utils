/// Transient feedback (`SnackBar`) helpers.
///
/// There were ~38 raw `ScaffoldMessenger.of(context).showSnackBar(...)` call
/// sites across the fleet and zero helpers, so every one of them re-decided
/// duration, styling, and whether to clear the previous snack bar. These
/// functions make that one decision.
library;

import 'package:design_system/src/status_colors.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// How long a neutral confirmation stays up.
const Duration _toastDuration = Duration(seconds: 3);

/// How long an error stays up. Longer than a toast: an error the user missed
/// is an error they will hit again.
const Duration _errorDuration = Duration(seconds: 5);

/// How long a bar with a button stays up: it must be read and then reached.
const Duration _actionDuration = Duration(seconds: 8);

/// Shows a neutral, transient confirmation ("Saved", "Copied").
///
/// [action] is one button in it: Undo, Open. Returns null when [context] is
/// gone or has no `ScaffoldMessenger` above it — which happens routinely when
/// an async callback completes after its screen was popped, and should not
/// throw.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showToast(
  BuildContext context,
  String message, {
  ({String label, VoidCallback onPressed})? action,
}) {
  return _show(context, Text(message), action: action);
}

/// Shows a transient error, in the danger hue.
///
/// Use for something that *failed*, not for something merely noteworthy —
/// the color is the signal, so spending it on routine confirmations makes a
/// real failure invisible.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showError(
  BuildContext context,
  String message, {
  ({String label, VoidCallback onPressed})? action,
}) {
  return _show(context, Text(message), error: true, action: action);
}

/// The same bar with [mark] in place of words, for an app that says things
/// with icons and numbers. Give [mark] its words in a `Semantics` label.
///
/// [error] makes it look and last like [showError]. [action] is one icon
/// button in it, with a label for a screen reader; the bar then stays as long
/// as one with a button in words.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showMark(
  BuildContext context,
  Widget mark, {
  bool error = false,
  ({IconData icon, String label, VoidCallback onPressed})? action,
}) {
  if (action == null) return _show(context, mark, error: error);
  final messenger = context.mounted ? ScaffoldMessenger.maybeOf(context) : null;
  if (messenger == null) return null;
  return _show(
    context,
    Row(
      children: [
        Expanded(child: mark),
        Builder(
          builder: (context) => IconButton(
            // The name sits on the icon: around the button it would be a node
            // of its own, and the button itself would have none.
            icon: Icon(action.icon, semanticLabel: action.label),
            // The bar has a fill of its own, so not the ink of the page but
            // that of the words, as [_show] sets it.
            color: DefaultTextStyle.of(context).style.color,
            onPressed: () {
              messenger.hideCurrentSnackBar();
              action.onPressed();
            },
          ),
        ),
      ],
    ),
    error: error,
    duration: _actionDuration,
  );
}

ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _show(
  BuildContext context,
  Widget content, {
  bool error = false,
  ({String label, VoidCallback onPressed})? action,
  Duration? duration,
}) {
  final messenger = context.mounted ? ScaffoldMessenger.maybeOf(context) : null;
  if (messenger == null) {
    return null;
  }
  // Replace rather than queue: a queued snack bar describes an action the
  // user has already moved on from, and shows up seconds late.
  messenger.clearSnackBars();
  final colors = context.statusColors;
  return messenger.showSnackBar(
    SnackBar(
      content: Builder(
        builder: (context) {
          // The fill of an error is fixed when it is shown, and so is its ink.
          // The plain bar takes its fill from the theme of the moment: an ink
          // from before a change of theme could not be read on it.
          final ink = error
              ? colors.onStatus
              : Theme.of(context).colorScheme.onInverseSurface;
          return IconTheme.merge(
            data: IconThemeData(color: ink),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: ink),
              child: content,
            ),
          );
        },
      ),
      backgroundColor: error ? colors.danger : null,
      action: action == null
          ? null
          : SnackBarAction(
              label: action.label,
              textColor: error ? colors.onStatus : null,
              onPressed: action.onPressed,
            ),
      persist: false,
      duration:
          duration ??
          (action != null
              ? _actionDuration
              : error
              ? _errorDuration
              : _toastDuration),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
    ),
  );
}
