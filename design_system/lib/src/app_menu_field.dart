/// A field that opens a menu: one of many.
library;

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A button that shows the choice and opens a menu to pick another one: in a
/// form, in an app bar, beside other buttons, above a list. There is one size
/// (kuhy, 2026-12-30: "always use the small one"). Use it instead of every
/// `Dropdown...` of Material.
///
/// It is as wide as the choice shown, and cuts it off where there is no room.
class AppMenuField<T> extends StatelessWidget {
  /// Creates a field that shows [initialValue] and offers [items].
  const AppMenuField({
    required this.items,
    required this.onChanged,
    required this.tooltip,
    this.initialValue,
    this.icon,
    this.on = false,
    this.showsLabel = false,
    super.key,
  });

  /// The choices, in the order the menu shows them.
  final List<DropdownMenuItem<T>> items;

  /// Called with the pick. Null turns the field off.
  final ValueChanged<T?>? onChanged;

  /// The choice shown. A new value here replaces the one shown.
  final T? initialValue;

  /// What it chooses, in one word ("Sort").
  final String tooltip;

  /// Icon before the choice.
  final Widget? icon;

  /// The gold fill, for a choice that changes what the page shows (a filter
  /// that is not on "all").
  final bool on;

  /// Whether [tooltip] is also drawn above the field, as in a form.
  final bool showsLabel;

  @override
  Widget build(BuildContext context) {
    if (!showsLabel) return _field();
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        ExcludeSemantics(
          child: Text(
            tooltip,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        _field(),
      ],
    );
  }

  Widget _field() {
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
              trailingIcon: item == shown ? const _ShownMark() : null,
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

/// The tick of the choice shown. A long menu opens scrolled to it.
class _ShownMark extends StatefulWidget {
  const _ShownMark();

  @override
  State<_ShownMark> createState() => _ShownMarkState();
}

class _ShownMarkState extends State<_ShownMark> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Only the menu, never the page behind it.
      Scrollable.maybeOf(
        context,
      )?.position.ensureVisible(context.findRenderObject()!, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) => const Icon(Icons.check);
}
