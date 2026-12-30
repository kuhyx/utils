/// The places of an app in its top bar, on a wide window.
library;

import 'package:design_system/src/buttons.dart';
import 'package:design_system/src/tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the places of an app as tabs, with their icons, in one row at the
/// top. A phone held upright shows the same [destinations] in a
/// `NavigationBar`. Use it instead of `NavigationRail` and `Drawer`: no app has
/// a side bar (kuhy, 2026-12-30: "always use top bars everywhere").
///
/// Put it in the `title` or the `bottom` of an `AppBar`, or above the page.
/// Where the row is too wide it scrolls.
class AppPlaces extends StatefulWidget implements PreferredSizeWidget {
  /// Creates the row, with the one at [selectedIndex] marked.
  const AppPlaces({
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    super.key,
  });

  /// The places, as for a `NavigationBar`.
  final List<NavigationDestination> destinations;

  /// The place that is open.
  final int selectedIndex;

  /// Called with the place that is tapped.
  final ValueChanged<int> onDestinationSelected;

  @override
  Size get preferredSize => const Size.fromHeight(AppButtonSize.touch);

  @override
  State<AppPlaces> createState() => _AppPlacesState();
}

class _AppPlacesState extends State<AppPlaces> with TickerProviderStateMixin {
  late TabController _tabs = _make();

  TabController _make() => TabController(
    length: widget.destinations.length,
    initialIndex: widget.selectedIndex,
    vsync: this,
  );

  @override
  void didUpdateWidget(AppPlaces old) {
    super.didUpdateWidget(old);
    if (_tabs.length != widget.destinations.length) {
      _tabs.dispose();
      _tabs = _make();
    } else if (_tabs.index != widget.selectedIndex) {
      _tabs.index = widget.selectedIndex;
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// A place that opens a page of its own leaves the mark where it was.
  void _tap(int at) {
    widget.onDestinationSelected(at);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _tabs.index != widget.selectedIndex) {
        _tabs.index = widget.selectedIndex;
      }
    });
  }

  @override
  Widget build(BuildContext context) => TabBar(
    controller: _tabs,
    isScrollable: true,
    tabAlignment: TabAlignment.center,
    onTap: _tap,
    tabs: [
      for (final (at, place) in widget.destinations.indexed)
        Tab(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.sm,
            children: [
              if (at == widget.selectedIndex)
                place.selectedIcon ?? place.icon
              else
                place.icon,
              if (place.label.isNotEmpty) Text(place.label),
            ],
          ),
        ),
    ],
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IntProperty('selectedIndex', widget.selectedIndex));
  }
}
