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

/// Shows a neutral, transient confirmation ("Saved", "Copied").
///
/// Returns null when [context] has no `ScaffoldMessenger` above it — which
/// happens routinely when an async callback completes after its screen was
/// popped, and should not throw.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showToast(
  BuildContext context,
  String message,
) {
  return _show(context, Text(message));
}

/// Shows a transient error, in the danger hue.
///
/// Use for something that *failed*, not for something merely noteworthy —
/// the color is the signal, so spending it on routine confirmations makes a
/// real failure invisible.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showError(
  BuildContext context,
  String message,
) {
  return _show(context, Text(message), error: true);
}

/// The same bar with [mark] in place of words, for an app that says things
/// with icons and numbers. Give [mark] its words in a `Semantics` label.
///
/// [error] makes it look and last like [showError].
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showMark(
  BuildContext context,
  Widget mark, {
  bool error = false,
}) {
  return _show(context, mark, error: error);
}

ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _show(
  BuildContext context,
  Widget content, {
  bool error = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) {
    return null;
  }
  // Replace rather than queue: a queued snack bar describes an action the
  // user has already moved on from, and shows up seconds late.
  messenger.clearSnackBars();
  final colors = context.statusColors;
  final foreground = error
      ? colors.onStatus
      : Theme.of(context).colorScheme.onInverseSurface;
  return messenger.showSnackBar(
    SnackBar(
      content: IconTheme.merge(
        data: IconThemeData(color: foreground),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: foreground),
          child: content,
        ),
      ),
      backgroundColor: error ? colors.danger : null,
      duration: error ? _errorDuration : _toastDuration,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
    ),
  );
}
