/// One cell of a grid the user picks from: a day, an hour, a number, a tile.
library;

import 'package:design_system/src/app_pill.dart';
import 'package:design_system/src/app_tap.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A day of a calendar, or an hour or a number of a picker. [tone] or [color]
/// says how the day went. The picked cell is an accent fill, like everything
/// else that is on; today has the accent line. A cell with no text is a tile
/// of a plan (a wall, a floor): a thin line shows where it is.
class AppDayCell extends StatelessWidget {
  /// Creates the cell that shows [text].
  const AppDayCell(
    this.text, {
    required this.onTap,
    this.label,
    this.tone = AppPillTone.neutral,
    this.color,
    this.icon,
    this.selected = false,
    this.today = false,
    this.muted = false,
    this.below,
    this.onLongPress,
    super.key,
  });

  /// The number; empty for a tile.
  final String text;

  /// What a tap does; null: this one cannot be picked.
  final VoidCallback? onTap;

  /// A second action, which must also be reachable without a long press.
  final VoidCallback? onLongPress;

  /// What a screen reader says: the whole date and how it went.
  final String? label;

  /// How it went. [icon] must say it too.
  final AppPillTone tone;

  /// The colour of a kind of day, when [tone] has none for it.
  final Color? color;

  /// A small sign beside the number.
  final IconData? icon;

  /// Whether it is the picked one.
  final bool selected;

  /// Whether it is today.
  final bool today;

  /// Whether it is out of the month, past or off.
  final bool muted;

  /// A second line: hours, a dot.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wash = color ?? tone.on(scheme);
    final ink = selected
        ? scheme.onPrimary
        // On a wash the muted ink is under 7:1; the wash is the fainter one.
        : muted && wash == null
        ? scheme.onSurfaceVariant
        : scheme.onSurface;
    final cell = DecoratedBox(
      decoration: BoxDecoration(
        color: selected
            ? scheme.primary
            : wash?.withValues(alpha: muted ? 0.12 : 0.24),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: today
            ? Border.all(color: scheme.primary, width: 2)
            : text.isEmpty
            ? Border.all(color: ink)
            : null,
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: DefaultTextStyle.merge(
            style: TextStyle(color: ink, fontSize: AppTextSize.label),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.xs / 2,
                  children: [
                    Text(text),
                    if (icon != null)
                      Icon(
                        icon,
                        size: AppTextSize.label,
                        color: selected || wash == null ? ink : wash,
                      ),
                  ],
                ),
                ?below,
              ],
            ),
          ),
        ),
      ),
    );
    return Semantics(
      selected: selected,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: onTap == null && onLongPress == null
            ? Semantics(
                label: label,
                excludeSemantics: label != null,
                child: cell,
              )
            : AppTap(
                label: label,
                onTap: onTap,
                onLongPress: onLongPress,
                child: ExcludeSemantics(excluding: label != null, child: cell),
              ),
      ),
    );
  }
}
