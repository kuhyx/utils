/// The small mark: a dot.
library;

import 'package:design_system/src/app_tone.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A dot beside a thing: new, busy, a weekend, the colour of a line in a
/// chart. [label] or the words beside it must say what it means.
class AppDot extends StatelessWidget {
  /// Creates a dot in [tone], or in [color] when the colour is the content.
  const AppDot({
    this.tone = AppTone.neutral,
    this.color,
    this.hollow = false,
    this.label,
    super.key,
  });

  /// Colour meaning.
  final AppTone tone;

  /// The colour of the thing itself: a category, a person.
  final Color? color;

  /// Draws only the line: not yet, or the other kind.
  final bool hollow;

  /// What a screen reader says, if no words beside it do.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? tone.iconColor(Theme.of(context).colorScheme);
    return Semantics(
      label: label,
      child: SizedBox.square(
        dimension: AppSpacing.sm,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: hollow ? null : ink,
            border: hollow ? Border.all(color: ink, width: 1.5) : null,
          ),
        ),
      ),
    );
  }
}
