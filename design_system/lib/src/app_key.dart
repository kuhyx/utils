/// A key of a keypad.
library;

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// What a key does.
enum AppKeyKind {
  /// Types a digit.
  digit,

  /// Changes what was typed: plus, clear.
  function,

  /// Ends the typing: equals, start.
  action,
}

/// A key of a calculator, a dial pad or a timer. It fills its cell of the
/// grid, so a keypad is as big as the screen allows.
class AppKey extends StatelessWidget {
  /// Creates a key.
  const AppKey({
    required this.child,
    required this.onPressed,
    this.kind = AppKeyKind.digit,
    this.onLongPress,
    super.key,
  });

  /// The digit, or an icon with a `semanticLabel`.
  final Widget child;

  /// Types it; null: off.
  final VoidCallback? onPressed;

  /// The second sign of the key, like the plus on a dial pad's zero.
  final VoidCallback? onLongPress;

  /// How it looks: an outlined, a quiet or a gold button.
  final AppKeyKind kind;

  // From the theme, so that the digit has the theme's font.
  static ButtonStyle _look(BuildContext context) => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size.square(AppSpacing.xxl)),
    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    textStyle: WidgetStatePropertyAll(
      Theme.of(context).textTheme.titleLarge?.copyWith(
        fontSize: AppTextSize.title,
        fontWeight: FontWeight.w500,
      ),
    ),
    iconSize: const WidgetStatePropertyAll(AppTextSize.title),
  );

  @override
  Widget build(BuildContext context) {
    final look = _look(context);
    final sign = FittedBox(fit: BoxFit.scaleDown, child: child);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xs / 2),
      child: SizedBox.expand(
        child: switch (kind) {
          AppKeyKind.digit => OutlinedButton(
            style: look,
            onPressed: onPressed,
            onLongPress: onLongPress,
            child: sign,
          ),
          AppKeyKind.function => TextButton(
            style: look,
            onPressed: onPressed,
            onLongPress: onLongPress,
            child: sign,
          ),
          AppKeyKind.action => FilledButton(
            style: look,
            onPressed: onPressed,
            onLongPress: onLongPress,
            child: sign,
          ),
        },
      ),
    );
  }
}
