/// The regular button's special variants, and the styles a plain one may take.
library;

import 'package:design_system/src/buttons.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// There is one button, and everything a finger presses is a variant of it
/// (kuhy, 2026-12-30). Flutter's own widgets are the plain variants, styled by
/// the theme: `FilledButton`, `OutlinedButton`, `TextButton`, and `IconButton`
/// for an icon alone. The one that Flutter lacks is the widget of this class:
/// [AppButton.floating]. What a slip of the finger must not do asks first:
/// `confirmDestructive` with a `wait`.
///
/// [filled] and [tinted] are the only styles an app may pass to a button.
class AppButton extends StatelessWidget {
  /// Floats over a page and may carry a [tone]: record, answer a call, end a
  /// call. Without a tone it is the main action of the page, and a plain
  /// `FloatingActionButton` is the same thing.
  ///
  /// The keys of a pad (a calculator, a dial pad, a timer) are floating buttons
  /// too (kuhy, 2026-12-31): one with a [sign] fills its cell of the grid, so a
  /// pad is as big as the screen allows.
  const AppButton.floating({
    required this.label,
    required this.onPressed,
    this.icon,
    this.sign,
    this.quiet = false,
    this.onLongPress,
    this.tone,
    this.heroTag,
    super.key,
  }) : assert((icon == null) != (sign == null), 'an icon or a sign');

  /// What it does. A floating button says it in its tooltip, a key of a pad
  /// only to a screen reader.
  final String label;

  /// Its icon.
  final IconData? icon;

  /// What stands on a key of a pad, in place of [icon]: a digit, an icon.
  final Widget? sign;

  /// Without the gold: most keys of a pad. The one that ends the typing
  /// (equals, start) is not quiet.
  final bool quiet;

  /// The second sign of a key, like the plus on a dial pad's zero.
  final VoidCallback? onLongPress;

  /// Its meaning; null: the main action of the page.
  final AppButtonTone? tone;

  /// What a floating button does; null: off.
  final VoidCallback? onPressed;

  /// Give each floating button its own tag when a page has two.
  final Object? heroTag;

  /// For a `FilledButton` or an `IconButton` that carries [tone].
  static ButtonStyle filled(AppButtonTone tone) => ButtonStyle(
    backgroundColor: faded(tone.fill),
    foregroundColor: faded(tone.onFill),
    iconColor: faded(tone.onFill),
  );

  /// For an `IconButton` without a fill that carries [tone], and for any
  /// button without a fill on a photo. A label is never coloured by a tone:
  /// danger red as text is under 4.5:1, so a dangerous label is [filled].
  static ButtonStyle tinted(AppButtonTone tone) => ButtonStyle(
    foregroundColor: faded(tone.ink),
    iconColor: faded(tone.ink),
    // A style knows no theme, and the shade of the dark one is 1.7:1 on paper.
    foregroundBuilder: (context, states, child) {
      final ink = faded(
        tone.inkOn(Theme.of(context).brightness),
      ).resolve(states);
      return IconTheme.merge(
        data: IconThemeData(color: ink),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: ink),
          child: child ?? const SizedBox.shrink(),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final strength = onPressed == null ? 0.5 : 1.0;
    final sign = this.sign;
    final fill = quiet ? scheme.surfaceContainerHighest : scheme.primary;
    final ink = quiet ? scheme.onSurface : scheme.onPrimary;
    final button = FloatingActionButton(
      heroTag: sign == null ? heroTag ?? label : null,
      tooltip: sign == null ? label : null,
      backgroundColor: (tone?.fill ?? fill).withValues(alpha: strength),
      foregroundColor: (tone?.onFill ?? ink).withValues(alpha: strength),
      onPressed: onPressed,
      child: sign == null ? Icon(icon) : _Sign(label: label, child: sign),
    );
    return sign == null ? button : _cell(context, button);
  }

  Widget _cell(BuildContext context, Widget button) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xs / 2),
    child: MergeSemantics(
      child: GestureDetector(
        onLongPress: Feedback.wrapForLongPress(onLongPress, context),
        child: SizedBox.expand(child: button),
      ),
    ),
  );
}

/// The digit or the icon of a key, never wider than the key.
class _Sign extends StatelessWidget {
  const _Sign({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    child: DefaultTextStyle.merge(
      style: const TextStyle(fontSize: AppTextSize.title),
      child: FittedBox(fit: BoxFit.scaleDown, child: child),
    ),
  );
}
