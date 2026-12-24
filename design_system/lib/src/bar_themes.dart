/// Looks of the bars an app is steered with: top, bottom, side and tabs.
library;

import 'package:design_system/src/theme_font.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Adds the bar specs to [base]. A bar has the page's own fill; the place the
/// user is at is an accent fill behind its icon.
ThemeData withBarThemes(ThemeData base) {
  final scheme = base.colorScheme;
  final font = themeFont(base);
  final here = IconThemeData(color: scheme.onPrimary, size: AppTextSize.title);
  final elsewhere = IconThemeData(
    color: scheme.onSurfaceVariant,
    size: AppTextSize.title,
  );
  final corners = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppRadius.lg),
  );
  TextStyle label({required bool selected}) => font.copyWith(
    fontSize: AppTextSize.label,
    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
    color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
  );
  bool isOn(Set<WidgetState> states) => states.contains(WidgetState.selected);
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 56,
      titleTextStyle: font.copyWith(
        color: scheme.onSurface,
        fontSize: AppTextSize.title,
        fontWeight: FontWeight.w600,
      ),
    ),
    bottomAppBarTheme: BottomAppBarThemeData(
      color: scheme.surface,
      elevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 80,
      backgroundColor: scheme.surface,
      elevation: 0,
      indicatorColor: scheme.primary,
      indicatorShape: corners,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => isOn(states) ? here : elsewhere,
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => label(selected: isOn(states)),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      elevation: 0,
      useIndicator: true,
      indicatorColor: scheme.primary,
      indicatorShape: corners,
      selectedIconTheme: here,
      unselectedIconTheme: elsewhere,
      selectedLabelTextStyle: label(selected: true),
      unselectedLabelTextStyle: label(selected: false),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: scheme.surface,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
    ),
    navigationDrawerTheme: NavigationDrawerThemeData(
      backgroundColor: scheme.surface,
      elevation: 0,
      indicatorColor: scheme.primary,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => isOn(states) ? here : elsewhere,
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => label(
          selected: isOn(states),
        ).copyWith(color: isOn(states) ? scheme.onPrimary : scheme.onSurface),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      indicatorColor: scheme.primary,
      indicatorSize: TabBarIndicatorSize.tab,
      labelColor: scheme.onSurface,
      unselectedLabelColor: scheme.onSurfaceVariant,
      labelStyle: label(selected: true),
      unselectedLabelStyle: label(selected: false),
      dividerColor: scheme.outline,
    ),
  );
}
