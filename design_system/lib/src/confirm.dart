/// Confirmation for destructive actions.
library;

import 'package:design_system/src/app_button.dart';
import 'package:design_system/src/buttons.dart';
import 'package:design_system/src/tokens.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Asks the user to confirm a destructive action, returning true if they do.
///
/// Exists because a delete with no confirmation and no undo is only *risky*
/// with a pointer — you have to travel to the control and press it. With a
/// keyboard it is one Tab away from a Return you were about to press anyway,
/// and the record is gone with nothing to recover it.
///
/// Defaults are chosen so the *safe* option is what a reflexive keypress hits:
/// Cancel is autofocused, and Escape dismisses. The destructive button is
/// styled with the error color but is deliberately not the default action.
///
/// With a [wait] the destructive button stays off until a progress bar is full:
/// for what a slip of the finger must not do (power off, panic).
///
/// Returns false when dismissed by Escape, by the barrier, or by Cancel.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  String cancelLabel = 'Cancel',
  Duration wait = Duration.zero,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _ConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      wait: wait,
    ),
  );
  return confirmed ?? false;
}

class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.wait,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final Duration wait;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog>
    with SingleTickerProviderStateMixin {
  // Preserved: a phone that shows no animations must not cut the wait short.
  late final _waited = AnimationController(
    vsync: this,
    duration: widget.wait,
    animationBehavior: AnimationBehavior.preserve,
    value: widget.wait == Duration.zero ? 1 : 0,
  );

  @override
  void initState() {
    super.initState();
    if (!_waited.isCompleted) _waited.forward();
  }

  @override
  void dispose() {
    _waited.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      // Escape dismisses as "no". Flutter's own barrier handles this on most
      // platforms, but the desktop surface for these apps is a Chrome `--app`
      // window where that cannot be assumed, and a confirmation the keyboard
      // cannot back out of is worse than no confirmation at all.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(false),
      },
      child: AlertDialog(
        title: Text(widget.title),
        content: widget.wait == Duration.zero
            ? Text(widget.message)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.md,
                children: [
                  Text(widget.message),
                  AnimatedBuilder(
                    animation: _waited,
                    builder: (_, _) => LinearProgressIndicator(
                      value: _waited.value,
                      semanticsLabel: 'Wait',
                    ),
                  ),
                ],
              ),
        actions: [
          TextButton(
            // Autofocused so the reflexive Return presses Cancel, not Delete.
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(widget.cancelLabel),
          ),
          AnimatedBuilder(
            animation: _waited,
            builder: (context, _) => FilledButton(
              style: AppButton.filled(AppButtonTone.danger),
              onPressed: _waited.isCompleted
                  ? () => Navigator.of(context).pop(true)
                  : null,
              child: Text(widget.confirmLabel),
            ),
          ),
        ],
      ),
    );
  }
}
