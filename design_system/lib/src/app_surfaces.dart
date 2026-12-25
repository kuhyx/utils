/// The plain surfaces: a panel, a well, a quote.
library;

import 'package:design_system/src/app_pill.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A strip of the page with its own fill, from edge to edge: a player bar, a
/// side column, the bar of a selection. A box with corners is an `AppCard`.
class AppPanel extends StatelessWidget {
  /// Creates a panel around [child].
  const AppPanel({required this.child, super.key});

  /// What it holds.
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: child,
  );
}

/// Program text or a result set into the page: code, a log, a table's output.
class AppWell extends StatelessWidget {
  /// Creates a well around [child].
  const AppWell({required this.child, super.key}) : text = null;

  /// Creates a well with [text] in the monospace face, which can be copied.
  const AppWell.code(String this.text, {super.key}) : child = null;

  /// What it holds.
  final Widget? child;

  /// The code.
  final String? text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(AppRadius.sm),
    ),
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md - AppSpacing.xs),
      child:
          child ??
          SelectableText(
            text!,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: AppTextSize.label,
            ),
          ),
    ),
  );
}

/// Someone else's words, or a part that belongs to the thing above: a line at
/// its start in the accent, a [tone] or the [color] of its category.
class AppQuote extends StatelessWidget {
  /// Creates a quote around [child].
  const AppQuote({required this.child, this.tone, this.color, super.key});

  /// What it holds.
  final Widget child;

  /// Colour meaning.
  final AppPillTone? tone;

  /// The colour of a category, when the colour is the content.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(
            color: color ?? tone?.iconColor(scheme) ?? scheme.primary,
            width: 3,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: AppSpacing.md - AppSpacing.xs,
        ),
        child: child,
      ),
    );
  }
}
