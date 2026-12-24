/// A message that stays in the page.
library;

import 'package:design_system/src/app_pill.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A message in the page: a wash of its tone, the width of the page. Unlike
/// Material's `MaterialBanner` it needs no action. For a message that leaves by
/// itself use `showToast` or `showError`.
class AppBanner extends StatelessWidget {
  /// Creates a banner that says [message].
  const AppBanner(
    this.message, {
    this.tone = AppPillTone.neutral,
    this.icon,
    this.action,
    super.key,
  });

  /// The words. They must say what the colour says.
  final String message;

  /// Colour meaning, the same set as for a pill.
  final AppPillTone tone;

  /// Icon before [message], in the tone's colour.
  final IconData? icon;

  /// What the reader can do about it, usually a `TextButton`.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: tone.decoration(scheme),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            spacing: AppSpacing.md,
            children: [
              if (icon != null) Icon(icon, color: tone.iconColor(scheme)),
              Expanded(
                child: Text(message, style: TextStyle(color: scheme.onSurface)),
              ),
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}
