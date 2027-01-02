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
///
/// With [onCpu] (a browser without WebGL) an outline sets a dialog or a sheet
/// apart, not a dark layer over the page: on a 4K screen the CPU needs 0.5 s
/// for that layer, at each key typed in the dialog.
ThemeData withSurfaceThemes(ThemeData base, {bool onCpu = false}) {
  final scheme = base.colorScheme;
  final font = themeFont(base);
  final barrier = onCpu ? Colors.transparent : null;
  final edge = onCpu ? BorderSide(color: scheme.outline) : BorderSide.none;
  // Flutter's calendar and clock do not take the look of a dialog by themselves.
  final dialogShape = _corners(AppRadius.lg).copyWith(side: edge);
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
      barrierColor: barrier,
      elevation: 0,
      shape: dialogShape,
      titleTextStyle: text.copyWith(
        fontSize: AppTextSize.subtitle,
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: text,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainer,
      modalBackgroundColor: scheme.surfaceContainer,
      modalBarrierColor: barrier,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: scheme.onSurfaceVariant,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.lg),
        ),
        side: edge,
      ),
      clipBehavior: Clip.antiAlias,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: scheme.surfaceContainer,
      elevation: 0,
      shape: dialogShape,
      // Material's own are at 60% strength: 4.4:1.
      subHeaderForegroundColor: scheme.onSurfaceVariant,
      toggleButtonTextStyle: font.copyWith(
        color: scheme.onSurfaceVariant,
        fontSize: AppTextSize.body,
      ),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: scheme.surfaceContainer,
      elevation: 0,
      shape: dialogShape,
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
    ),
  );
}
