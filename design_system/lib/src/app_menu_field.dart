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
///
/// [AppMenuField.small] is the same choice in the space of a button.
class AppMenuField<T> extends StatelessWidget {
  /// Creates a field that shows [initialValue] and offers [items].
  const AppMenuField({
    required this.items,
    required this.onChanged,
    this.initialValue,
    this.decoration = const InputDecoration(),
    super.key,
  }) : _isSmall = false,
       tooltip = null,
       icon = null,
       on = false;

  /// A button that shows the choice and opens the menu: in an app bar, beside
  /// other buttons, above a list. It is as wide as the choice shown, and cuts
  /// it off where there is no room.
  const AppMenuField.small({
    required this.items,
    required this.onChanged,
    required String this.tooltip,
    this.initialValue,
    this.icon,
    this.on = false,
    super.key,
  }) : _isSmall = true,
       decoration = const InputDecoration();

  final bool _isSmall;

  /// The choices, in the order the menu shows them.
  final List<DropdownMenuItem<T>> items;

  /// Called with the pick. Null turns the field off.
  final ValueChanged<T?>? onChanged;

  /// The choice shown. A new value here replaces the one shown.
  final T? initialValue;

  /// Label, hint, leading icon and error, as for a `TextField`.
  final InputDecoration decoration;

  /// What a small field chooses ("Sort by"). Empty: it has none.
  final String? tooltip;

  /// Icon before the choice of a small field.
  final Widget? icon;

  /// The gold fill, for a small field whose choice changes what the page shows
  /// (a filter that is not on "all").
  final bool on;

  @override
  Widget build(BuildContext context) {
    if (_isSmall) return _small();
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

  Widget _small() {
    final shown = items.where((item) => item.value == initialValue).firstOrNull;
    return MenuAnchor(
      menuChildren: [
        for (final item in items)
          Semantics(
            selected: item == shown,
            child: MenuItemButton(
              onPressed: item.enabled && onChanged != null
                  ? () {
                      item.onTap?.call();
                      onChanged!(item.value);
                    }
                  : null,
              trailingIcon: item == shown ? const Icon(Icons.check) : null,
              child: item.child,
            ),
          ),
      ],
      builder: (context, menu, _) => Tooltip(
        message: tooltip,
        child: (on ? FilledButton.new : OutlinedButton.new)(
          onPressed: onChanged == null
              ? null
              : () => menu.isOpen ? menu.close() : menu.open(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.xs,
            children: [
              ?icon,
              if (shown != null)
                Flexible(
                  child: DefaultTextStyle.merge(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: shown.child,
                  ),
                ),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}
