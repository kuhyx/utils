/// A card, with or without a tap.
library;

import 'package:design_system/src/focus_ring.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Content on its own surface. Replaces `InkWell` or `GestureDetector` around
/// a decorated `Container`: with [onTap] the whole card is one button that the
/// keyboard reaches and a screen reader names.
class AppCard extends StatefulWidget {
  /// Creates a card around [child].
  const AppCard({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.margin = EdgeInsets.zero,
    super.key,
  });

  /// What the card holds.
  final Widget child;

  /// Makes the card a button.
  final VoidCallback? onTap;

  /// A second action, which must also be reachable without a long press.
  final VoidCallback? onLongPress;

  /// Draws the accent line that marks the picked card of a group.
  final bool selected;

  /// Space between the card's edge and [child]. Zero for a picture.
  final EdgeInsetsGeometry padding;

  /// Space around the card.
  final EdgeInsetsGeometry margin;

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: widget.padding, child: widget.child);
    final tappable = widget.onTap != null || widget.onLongPress != null;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // On a sheet, a dialog or another card the usual fill would not show.
    final onSameFill =
        Material.maybeOf(context)?.color == scheme.surfaceContainer;
    final fill = onSameFill
        ? scheme.surface
        : theme.cardTheme.color ?? scheme.surfaceContainer;
    final card = Card(
      color: fill,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: widget.selected
            ? BorderSide(color: scheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: tappable
          ? Semantics(
              button: true,
              selected: widget.selected,
              child: InkWell(
                onTap: widget.onTap,
                onLongPress: widget.onLongPress,
                onFocusChange: (focused) => setState(() => _focused = focused),
                // The same look as the see-through colour, without its price:
                // a browser that draws on the CPU needs 13 ms for one card.
                hoverColor: Color.alphaBlend(theme.hoverColor, fill),
                child: content,
              ),
            )
          : content,
    );
    // Around the card: the card clips what is drawn on it to its own edge.
    return Padding(
      padding: widget.margin,
      child: FocusRingBox(focused: _focused, radius: AppRadius.md, child: card),
    );
  }
}
