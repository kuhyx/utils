/// The regular button's special variants, and the styles a plain one may take.
library;

import 'package:design_system/src/buttons.dart';
import 'package:design_system/src/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// There is one button, and everything a finger presses is a variant of it
/// (kuhy, 2026-12-30). Flutter's own widgets are the plain variants, styled by
/// the theme: `FilledButton`, `OutlinedButton`, `TextButton`, and `IconButton`
/// for an icon alone. The two that Flutter lacks are the widgets of this class:
/// [AppButton.floating] and [AppButton.hold].
///
/// [filled] and [tinted] are the only styles an app may pass to a button.
class AppButton extends StatelessWidget {
  /// Floats over a page and may carry a [tone]: record, answer a call, end a
  /// call. Without a tone it is the main action of the page, and a plain
  /// `FloatingActionButton` is the same thing.
  const AppButton.floating({
    required IconData this.icon,
    required this.label,
    required this.onPressed,
    this.tone,
    this.heroTag,
    super.key,
  }) : _floats = true,
       onHeld = null,
       onReleased = null,
       hold = Duration.zero,
       showsLabel = false;

  /// No slip of a finger can press it: it fills up while it is held and runs
  /// [onHeld] when it is full. For an action that a dialog would only slow
  /// down (power off, panic). A screen reader runs it with a long press.
  const AppButton.hold({
    required this.label,
    required this.onHeld,
    this.icon,
    AppButtonTone this.tone = AppButtonTone.danger,
    this.hold = const Duration(seconds: 1),
    this.showsLabel = true,
    this.onReleased,
    super.key,
  }) : _floats = false,
       onPressed = null,
       heroTag = null;

  final bool _floats;

  /// What it does. A floating button says it in its tooltip.
  final String label;

  /// Icon before [label], or alone.
  final IconData? icon;

  /// Its meaning; null: the main action of the page.
  final AppButtonTone? tone;

  /// What a floating button does; null: off.
  final VoidCallback? onPressed;

  /// Give each floating button its own tag when a page has two.
  final Object? heroTag;

  /// Runs once it was held to the end; null: off.
  final VoidCallback? onHeld;

  /// How long to hold.
  final Duration hold;

  /// False: only [icon] is drawn and a screen reader says [label].
  final bool showsLabel;

  /// The finger left too early, a tap too: the place to say "hold it".
  final VoidCallback? onReleased;

  /// For a `FilledButton` or an `IconButton` that carries [tone].
  static ButtonStyle filled(AppButtonTone tone) => ButtonStyle(
    backgroundColor: faded(tone.fill),
    foregroundColor: faded(tone.onFill),
    iconColor: faded(tone.onFill),
  );

  /// For an `IconButton` without a fill that carries [tone], and for any
  /// button without a fill on a photo. A label is never coloured by a tone:
  /// danger red as text is under 4.5:1, so a dangerous label is [filled].
  static ButtonStyle tinted(AppButtonTone tone) =>
      ButtonStyle(foregroundColor: faded(tone.ink), iconColor: faded(tone.ink));

  @override
  Widget build(BuildContext context) {
    if (!_floats) return _Hold(this);
    final scheme = Theme.of(context).colorScheme;
    final strength = onPressed == null ? 0.5 : 1.0;
    return FloatingActionButton(
      heroTag: heroTag ?? label,
      tooltip: label,
      backgroundColor: (tone?.fill ?? scheme.primary).withValues(
        alpha: strength,
      ),
      foregroundColor: (tone?.onFill ?? scheme.onPrimary).withValues(
        alpha: strength,
      ),
      onPressed: onPressed,
      child: Icon(icon),
    );
  }
}

class _Hold extends StatefulWidget {
  const _Hold(this.button);

  final AppButton button;

  @override
  State<_Hold> createState() => _HoldState();
}

class _HoldState extends State<_Hold> with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: widget.button.hold,
    reverseDuration: AppDuration.base,
  )..addStatusListener(_step);

  void _step(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    HapticFeedback.heavyImpact().ignore();
    _fill.value = 0;
    widget.button.onHeld?.call();
  }

  void _press() {
    HapticFeedback.selectionClick().ignore();
    _fill
      ..duration = widget.button.hold
      ..forward(from: 0).ignore();
  }

  void _release() {
    if (_fill.status != AnimationStatus.forward) return;
    _fill.reverse().ignore();
    widget.button.onReleased?.call();
  }

  /// The words of every other button.
  TextStyle _words(BuildContext context) {
    final theme = Theme.of(context);
    return theme.filledButtonTheme.style?.textStyle?.resolve(const {}) ??
        theme.textTheme.labelLarge!;
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.button.onHeld != null;
    final strength = on ? 1.0 : 0.5;
    final ink = widget.button.tone!.onFill.withValues(alpha: strength);
    return Semantics(
      button: true,
      enabled: on,
      label: widget.button.label,
      onLongPress: widget.button.onHeld,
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
          if (on && widget.button.onReleased != null)
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (tap) => tap.onTap = widget.button.onReleased,
                ),
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: (AppButtonSize.touch - AppButtonSize.height) / 2,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: ColoredBox(
              color: widget.button.tone!.fill.withValues(alpha: strength),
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
                        if (widget.button.icon != null)
                          Icon(
                            widget.button.icon,
                            color: ink,
                            size: AppButtonSize.icon,
                          ),
                        if (widget.button.showsLabel ||
                            widget.button.icon == null)
                          Flexible(
                            // As in Material's buttons: the words take nothing
                            // from the text around the button.
                            child: DefaultTextStyle(
                              style: _words(context).copyWith(color: ink),
                              textAlign: TextAlign.center,
                              child: Text(widget.button.label),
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
