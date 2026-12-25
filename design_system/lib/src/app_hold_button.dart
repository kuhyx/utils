/// A button that works only when it is held.
library;

import 'package:design_system/src/buttons.dart';
import 'package:design_system/src/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A button that no slip of a finger can press: it fills up while it is held
/// and runs [onHeld] when it is full. For an action that a dialog would only
/// slow down (power off, panic). A screen reader runs it with a long press.
class AppHoldButton extends StatefulWidget {
  /// Creates the button.
  const AppHoldButton({
    required this.label,
    required this.onHeld,
    this.icon,
    this.tone = AppButtonTone.danger,
    this.hold = const Duration(seconds: 1),
    this.showsLabel = true,
    this.onReleased,
    super.key,
  });

  /// What it does.
  final String label;

  /// Runs once it was held to the end; null: off.
  final VoidCallback? onHeld;

  /// Icon before [label], or alone.
  final IconData? icon;

  /// Its meaning.
  final AppButtonTone tone;

  /// How long to hold.
  final Duration hold;

  /// False: only [icon] is drawn and a screen reader says [label].
  final bool showsLabel;

  /// The finger left too early, a tap too: the place to say "hold it".
  final VoidCallback? onReleased;

  @override
  State<AppHoldButton> createState() => _AppHoldButtonState();
}

class _AppHoldButtonState extends State<AppHoldButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: widget.hold,
    reverseDuration: AppDuration.base,
  )..addStatusListener(_step);

  void _step(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    HapticFeedback.heavyImpact().ignore();
    _fill.value = 0;
    widget.onHeld?.call();
  }

  void _press() {
    HapticFeedback.selectionClick().ignore();
    _fill
      ..duration = widget.hold
      ..forward(from: 0).ignore();
  }

  void _release() {
    if (_fill.status != AnimationStatus.forward) return;
    _fill.reverse().ignore();
    widget.onReleased?.call();
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onHeld != null;
    final strength = on ? 1.0 : 0.5;
    final ink = widget.tone.onFill.withValues(alpha: strength);
    return Semantics(
      button: true,
      enabled: on,
      label: widget.label,
      onLongPress: widget.onHeld,
      excludeSemantics: true,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          // From here on the finger holds; it no longer scrolls the page.
          if (on)
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer
                >(
                  () => LongPressGestureRecognizer(
                    duration: const Duration(milliseconds: 100),
                  ),
                  (press) => press
                    ..onLongPress = _press
                    ..onLongPressUp = _release
                    ..onLongPressCancel = _release,
                ),
          // A tap is over before the hold starts, and a scroll is not a tap.
          if (on && widget.onReleased != null)
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (tap) => tap.onTap = widget.onReleased,
                ),
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: (AppButtonSize.touch - AppButtonSize.height) / 2,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: ColoredBox(
              color: widget.tone.fill.withValues(alpha: strength),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _fill,
                      builder: (context, _) => FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: _fill.value,
                        child: const ColoredBox(color: AppPalette.textOnDark),
                      ),
                    ),
                  ),
                  Container(
                    constraints: const BoxConstraints(
                      minHeight: AppButtonSize.height,
                      minWidth: AppButtonSize.touch,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppButtonSize.side,
                      vertical: AppSpacing.xs,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: AppSpacing.sm,
                      children: [
                        if (widget.icon != null)
                          Icon(
                            widget.icon,
                            color: ink,
                            size: AppButtonSize.icon,
                          ),
                        if (widget.showsLabel || widget.icon == null)
                          Flexible(
                            child: Text(
                              widget.label,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    color: ink,
                                    fontSize: AppTextSize.label,
                                    fontWeight: FontWeight.w500,
                                  ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
