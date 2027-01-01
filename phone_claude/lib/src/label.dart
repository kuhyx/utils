/// Says on screen who answered.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phone_claude/src/types.dart';

/// Small text under an answer. Shows nothing for the desktop.
class AnsweredByLabel extends StatelessWidget {
  /// Creates it. [languageCode] is `pl` or `en`; null follows the app's locale.
  const AnsweredByLabel(this.by, {this.languageCode, super.key});

  /// Who answered.
  final AnsweredBy by;

  /// Overrides the app's locale, for an app that is Polish without one.
  final String? languageCode;

  @override
  Widget build(BuildContext context) {
    if (by == AnsweredBy.desktop) return const SizedBox.shrink();
    final polish =
        (languageCode ?? Localizations.maybeLocaleOf(context)?.languageCode) ==
        'pl';
    final small = by == AnsweredBy.phoneModel;
    // The small model can be wrong, so it asks for a look.
    final text = !small
        ? 'Claude'
        : polish
        ? 'Sprawdź'
        : 'Check';
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          small ? Icons.warning_amber_rounded : Icons.smartphone,
          size: AppSpacing.md,
          color: small ? context.statusColors.warning : muted,
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            text,
            style: TextStyle(fontSize: AppTextSize.caption, color: muted),
          ),
        ),
      ],
    );
  }
}
