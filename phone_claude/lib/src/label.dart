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
    final text = switch ((small, polish)) {
      (false, false) => 'Answered by Claude on the phone',
      (false, true) => 'Odpowiedział Claude na telefonie',
      (true, false) => 'Answered by the small model on the phone: check it',
      (true, true) => 'Odpowiedział mały model na telefonie: sprawdź to',
    };
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          small ? Icons.warning_amber_rounded : Icons.smartphone,
          size: AppSpacing.md,
          color: small ? AppPalette.warning : muted,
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
