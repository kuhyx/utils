/// The floating button with a meaning.
library;

import 'package:design_system/src/buttons.dart';
import 'package:material_ui/material_ui.dart';

/// A button that floats over a page and carries a tone: record, answer a call,
/// end a call. Without a tone it is a plain `FloatingActionButton`.
class AppFab extends StatelessWidget {
  /// Creates the button.
  const AppFab({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.tone,
    this.heroTag,
    super.key,
  });

  /// What it shows.
  final IconData icon;

  /// What a screen reader and the tooltip say.
  final String label;

  /// What it does; null: off.
  final VoidCallback? onPressed;

  /// Its meaning; null: the main action of the page.
  final AppButtonTone? tone;

  /// Give each its own tag when a page has two.
  final Object? heroTag;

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
