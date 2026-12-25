/// A chat message.
library;

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The bubble of one message. The fill says who wrote it: gold is the user.
/// The sender, the time and the side of the page are the app's.
class AppBubble extends StatelessWidget {
  /// Creates a bubble around [child].
  const AppBubble({
    required this.mine,
    required this.child,
    this.onLongPress,
    this.onTap,
    this.selected = false,
    super.key,
  });

  /// Whether the user wrote it.
  final bool mine;

  /// Text, a photo, a file.
  final Widget child;

  /// Opens what can be done with the message.
  final VoidCallback? onLongPress;

  /// Opens the message.
  final VoidCallback? onTap;

  /// Marks the message a search found or the user picked.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = mine ? scheme.onPrimary : scheme.onSurface;
    return Material(
      color: mine ? scheme.primary : scheme.surfaceContainerHighest,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: selected
            ? BorderSide(
                color: mine ? scheme.onSurface : scheme.primary,
                width: 2,
              )
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md - AppSpacing.xs,
            vertical: AppSpacing.sm,
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: ink),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: ink, fontSize: AppTextSize.body),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
