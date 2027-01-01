/// The small marks: a dot, a row of page dots, a pin.
library;

import 'package:design_system/src/app_pill.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A dot beside a thing: new, busy, a weekend, the colour of a line in a
/// chart. [label] or the words beside it must say what it means.
class AppDot extends StatelessWidget {
  /// Creates a dot in [tone], or in [color] when the colour is the content.
  const AppDot({
    this.tone = AppPillTone.neutral,
    this.color,
    this.hollow = false,
    this.label,
    super.key,
  });

  /// Colour meaning.
  final AppPillTone tone;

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

/// Which of a few pages is shown, or how many steps of a few are done.
class AppPageDots extends StatelessWidget {
  /// Creates [count] dots with the one at [current] on.
  const AppPageDots({
    required this.count,
    required this.current,
    this.upTo = false,
    super.key,
  });

  /// How many there are.
  final int count;

  /// The one that is on, from 0.
  final int current;

  /// Also turns on the ones before it: steps that are done.
  final bool upTo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '${current + 1} / $count',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.sm,
        children: [
          for (var at = 0; at < count; at++)
            AppDot(
              color: at == current || (upTo && at < current)
                  ? scheme.primary
                  : scheme.outline,
            ),
        ],
      ),
    );
  }
}

/// The contrast of two colours, as WCAG counts it.
double _ratio(Color a, Color b) {
  final one = a.computeLuminance() + 0.05;
  final two = b.computeLuminance() + 0.05;
  return one > two ? one / two : two / one;
}

/// A round mark with a sign in it: a place on a map, a person's letter, the
/// number of today.
class AppPin extends StatelessWidget {
  /// Creates a pin around [child], an icon or one or two letters.
  const AppPin({required this.child, this.color, super.key});

  /// The sign.
  final Widget child;

  /// The colour of the thing; null: the accent.
  final Color? color;

  /// Both sides.
  static const double size = 28;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = color ?? scheme.primary;
    final ink =
        _ratio(AppPalette.textOnDark, fill) > _ratio(AppPalette.onFill, fill)
        ? AppPalette.textOnDark
        : AppPalette.onFill;
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: fill,
          border: Border.all(color: scheme.surface, width: 2),
        ),
        child: Center(
          child: IconTheme.merge(
            data: IconThemeData(color: ink, size: AppTextSize.body),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: ink,
                fontSize: AppTextSize.caption,
                fontWeight: FontWeight.w500,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
