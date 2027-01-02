/// The floating button, and the keys of a pad.
library;

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// There is one button, and everything a finger presses is a variant of it
/// (kuhy, 2026-12-30). Flutter's own widgets are the plain variants, styled by
/// the theme: `FilledButton`, `OutlinedButton`, `TextButton`, and `IconButton`
/// for an icon alone. The one that Flutter lacks is the widget of this class:
/// [AppButton.floating]. What a slip of the finger must not do asks first:
/// `confirmDestructive` with a `wait`.
///
/// An app passes no style to a button.
class AppButton extends StatelessWidget {
  /// Floats over a page: record, answer a call. It is the main action of the
  /// page, and a plain `FloatingActionButton` is the same thing. Of two side by
  /// side the other one is [quiet]: decline a call.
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

  /// Without the gold: most keys of a pad, and the second of two floating
  /// buttons. The one that ends the typing (equals, start) is not quiet.
  final bool quiet;

  /// The second sign of a key, like the plus on a dial pad's zero.
  final VoidCallback? onLongPress;

  /// What a floating button does; null: off.
  final VoidCallback? onPressed;

  /// Give each floating button its own tag when a page has two.
  final Object? heroTag;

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
      backgroundColor: fill.withValues(alpha: strength),
      foregroundColor: ink.withValues(alpha: strength),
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
