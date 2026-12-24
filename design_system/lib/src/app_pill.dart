/// A small label that states something and cannot be pressed.
library;

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// What an [AppPill] says about the thing it is on.
enum AppPillTone {
  /// A plain fact: a count, a type, a date.
  neutral(null),

  /// Being worked on, or new.
  info(AppPalette.info),

  /// Done or healthy.
  success(AppPalette.success),

  /// Needs attention soon.
  warning(AppPalette.warning),

  /// Failed or overdue.
  danger(AppPalette.danger);

  const AppPillTone(this.color);

  /// Colour of the wash and the icon; null takes the neutral surface.
  final Color? color;
}

/// A status or a count beside something. For a thing that can be pressed or
/// picked use a chip; for unread counts on an icon use Material's `Badge`.
class AppPill extends StatelessWidget {
  /// Creates a pill that says [label].
  const AppPill(
    this.label, {
    this.tone = AppPillTone.neutral,
    this.icon,
    super.key,
  });

  /// The words or the number.
  final String label;

  /// Colour meaning. The words must say it too: colour alone is not read by
  /// everyone.
  final AppPillTone tone;

  /// Icon before [label], in the tone's colour.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = tone.color;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color?.withValues(alpha: 0.16) ?? scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(
          color: color?.withValues(alpha: 0.4) ?? scheme.outline,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs / 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.xs,
          children: [
            if (icon != null)
              Icon(icon, size: 16, color: color ?? scheme.onSurfaceVariant),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: AppTextSize.label,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
