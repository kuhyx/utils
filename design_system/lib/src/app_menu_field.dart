/// A field that opens a menu: one of many.
library;

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Looks like a text field (48 px, 16 px words) and opens a menu to pick one
/// thing. Use it instead of `DropdownButtonFormField`, which takes its words
/// from the title style (20 px, so the field grows to 54 px), and of
/// `DropdownMenu`, which grows to 56 px around its arrow.
///
/// It fills the width it gets. In a `Row` or a `Wrap` put it in an `Expanded`,
/// or in an `IntrinsicWidth` to make it as wide as its longest choice.
class AppMenuField<T> extends StatelessWidget {
  /// Creates a field that shows [initialValue] and offers [items].
  const AppMenuField({
    required this.items,
    required this.onChanged,
    this.initialValue,
    this.decoration = const InputDecoration(),
    super.key,
  });

  /// The choices, in the order the menu shows them.
  final List<DropdownMenuItem<T>> items;

  /// Called with the pick. Null turns the field off.
  final ValueChanged<T?>? onChanged;

  /// The choice shown. A new value here replaces the one shown.
  final T? initialValue;

  /// Label, hint, leading icon and error, as for a `TextField`.
  final InputDecoration decoration;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DropdownButtonFormField<T>(
      initialValue: initialValue,
      items: items,
      onChanged: onChanged,
      decoration: decoration,
      isExpanded: true,
      style: theme.textTheme.bodyLarge,
      dropdownColor: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      elevation: 0,
    );
  }
}
