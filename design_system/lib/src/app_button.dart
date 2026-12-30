/// The regular button's special variants, and the styles a plain one may take.
library;

import 'package:design_system/src/buttons.dart';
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
  const AppButton.floating({
    required IconData this.icon,
    required this.label,
    required this.onPressed,
    this.tone,
    this.heroTag,
    super.key,
  });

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
