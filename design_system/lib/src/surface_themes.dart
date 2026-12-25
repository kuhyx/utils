/// Looks of everything that holds content: cards, dialogs, menus, rows, bars.
///
/// Depth is one fill step per layer (page, card and bar, menu), never a
/// shadow. Corners grow with the layer: 8 px, then 12 px, then 16 px.
library;

import 'package:design_system/src/theme_font.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

RoundedRectangleBorder _corners(double radius) =>
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

/// Adds the card, dialog, sheet, menu, list row and message specs to [base].
ThemeData withSurfaceThemes(ThemeData base) {
  final scheme = base.colorScheme;
  final font = themeFont(base);
  final menuStyle = MenuStyle(
    backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHighest),
    elevation: const WidgetStatePropertyAll(0),
    side: WidgetStatePropertyAll(BorderSide(color: scheme.outline)),
    shape: WidgetStatePropertyAll(_corners(AppRadius.sm)),
  );
  final text = font.copyWith(
    color: scheme.onSurface,
    fontSize: AppTextSize.body,
  );
  return base.copyWith(
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer,
      elevation: 0,
      shape: _corners(AppRadius.md),
      clipBehavior: Clip.antiAlias,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainer,
      elevation: 0,
      shape: _corners(AppRadius.lg),
      titleTextStyle: text.copyWith(
        fontSize: AppTextSize.subtitle,
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: text,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainer,
      modalBackgroundColor: scheme.surfaceContainer,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: scheme.onSurfaceVariant,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHighest,
      elevation: 0,
      shape: _corners(
        AppRadius.sm,
      ).copyWith(side: BorderSide(color: scheme.outline)),
      textStyle: text,
    ),
    menuTheme: MenuThemeData(style: menuStyle),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: menuStyle,
      textStyle: text,
      // Flutter puts 4 px around the 48 px arrow; the field stays 48 px high.
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        suffixIconConstraints: const BoxConstraints(
          minWidth: 48,
          maxHeight: 48,
        ),
      ),
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size.square(48)),
        textStyle: WidgetStatePropertyAll(
          font.copyWith(fontSize: AppTextSize.body),
        ),
        foregroundColor: WidgetStatePropertyAll(scheme.onSurface),
        visualDensity: VisualDensity.standard,
      ),
    ),
    listTileTheme: ListTileThemeData(
      minTileHeight: 56,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      shape: _corners(AppRadius.sm),
      iconColor: scheme.onSurfaceVariant,
      titleTextStyle: text,
      subtitleTextStyle: font.copyWith(
        color: scheme.onSurfaceVariant,
        fontSize: AppTextSize.label,
      ),
      leadingAndTrailingTextStyle: font.copyWith(
        color: scheme.onSurfaceVariant,
        fontSize: AppTextSize.label,
      ),
      selectedColor: scheme.onPrimary,
      selectedTileColor: scheme.primary,
      visualDensity: VisualDensity.standard,
    ),
    expansionTileTheme: ExpansionTileThemeData(
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: scheme.onSurfaceVariant,
      collapsedIconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
      collapsedTextColor: scheme.onSurface,
    ),
    dataTableTheme: DataTableThemeData(
      headingTextStyle: font.copyWith(
        color: scheme.onSurfaceVariant,
        fontSize: AppTextSize.label,
        fontWeight: FontWeight.w600,
      ),
      dataTextStyle: text,
      dividerThickness: 1,
    ),
    bannerTheme: MaterialBannerThemeData(
      backgroundColor: scheme.surfaceContainerHighest,
      contentTextStyle: text,
      elevation: 0,
      dividerColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: _corners(AppRadius.sm),
      // Material's own choice falls back to a color as dark as the light
      // theme's bar.
      actionTextColor: scheme.onInverseSurface,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: scheme.outline),
      ),
      textStyle: font.copyWith(
        color: scheme.onSurface,
        fontSize: AppTextSize.label,
      ),
    ),
    badgeTheme: BadgeThemeData(
      backgroundColor: scheme.error,
      textColor: scheme.onError,
      textStyle: font.copyWith(
        fontSize: AppTextSize.caption,
        fontWeight: FontWeight.w600,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.outline,
      linearMinHeight: AppSpacing.xs,
      borderRadius: BorderRadius.circular(AppSpacing.xs / 2),
      strokeWidth: AppSpacing.xs,
    ),
  );
}
