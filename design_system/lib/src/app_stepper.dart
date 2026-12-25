/// A small number with a minus and a plus.
library;

import 'package:design_system/src/buttons.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Changes a small number one by one. Four fit side by side on a phone.
class AppStepper extends StatelessWidget {
  /// Creates the stepper that shows [value].
  const AppStepper({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    this.showsLabel = false,
    super.key,
  });

  /// What the number counts.
  final String label;

  /// The number, with its unit if it has one.
  final String value;

  /// One less; null: it is the least.
  final VoidCallback? onMinus;

  /// One more; null: it is the most.
  final VoidCallback? onPlus;

  /// Whether [label] is drawn above, not only said by a screen reader.
  final bool showsLabel;

  static const double _width = 32;

  Widget _step(IconData icon, String sign, VoidCallback? onPressed) =>
      IconButton(
        tooltip: '$label $sign',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(
          width: _width,
          height: AppButtonSize.touch,
        ),
        style: const ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(_width, 0)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          iconSize: WidgetStatePropertyAll(AppButtonSize.icon),
        ),
        onPressed: onPressed,
        icon: Icon(icon),
      );

  @override
  Widget build(BuildContext context) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _step(Icons.remove, '−', onMinus),
        Flexible(
          child: Semantics(
            label: '$label $value',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 24),
              child: Text(
                value,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        _step(Icons.add, '+', onPlus),
      ],
    );
    return showsLabel
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: AppTextSize.caption),
                ),
              ),
              row,
            ],
          )
        : row;
  }
}
