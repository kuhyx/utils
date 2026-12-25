/// Looks of everything that is on, off or picked.
///
/// One rule for all of them: what is on is an accent fill with
/// [AppPalette.onFill] on it, the same pair as a filled button.
library;

import 'package:design_system/src/focus_ring.dart';
import 'package:design_system/src/theme_font.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Adds the switch, checkbox, radio, slider, chip and segment specs to [base].
ThemeData withSelectionThemes(ThemeData base) {
  final scheme = base.colorScheme;
  final font = themeFont(base);
  final corners = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppRadius.sm),
  );
  return base.copyWith(
    switchTheme: SwitchThemeData(
      trackColor: _onOff(scheme.primary, scheme.surfaceContainerHighest),
      thumbColor: _onOff(scheme.onPrimary, scheme.onSurfaceVariant),
      trackOutlineColor: _onOff(scheme.primary, scheme.outline),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: _onOff(scheme.primary, Colors.transparent),
      checkColor: WidgetStatePropertyAll(scheme.onPrimary),
      // Null on a ticked box leaves it without a line, as it was.
      side: WidgetStateBorderSide.resolveWith(
        (states) =>
            focusRing(states) ??
            (states.contains(WidgetState.selected)
                ? null
                : BorderSide(color: scheme.onSurfaceVariant, width: 2)),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.xs),
      ),
    ),
    radioTheme: RadioThemeData(
      fillColor: _onOff(scheme.primary, scheme.onSurfaceVariant),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: AppSpacing.xs,
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.outline,
      thumbColor: scheme.primary,
      valueIndicatorColor: scheme.primary,
      valueIndicatorTextStyle: font.copyWith(
        color: scheme.onPrimary,
        fontSize: AppTextSize.label,
      ),
    ),
    chipTheme: ChipThemeData(
      color: _onOff(scheme.primary, scheme.surfaceContainer),
      side: _OnOffSide(scheme.primary, scheme.outline),
      shape: _LineInside(borderRadius: corners.borderRadius),
      labelStyle: font.copyWith(
        fontSize: AppTextSize.label,
        color: _OnOffColor(scheme.onPrimary, scheme.onSurface),
      ),
      secondaryLabelStyle: font.copyWith(
        fontSize: AppTextSize.label,
        color: _OnOffColor(scheme.onPrimary, scheme.onSurface),
      ),
      iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 18),
      checkmarkColor: scheme.onPrimary,
      deleteIconColor: scheme.onSurfaceVariant,
      elevation: 0,
      pressElevation: 0,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size.square(48)),
        backgroundColor: _onOff(scheme.primary, scheme.surfaceContainer),
        foregroundColor: _onOff(scheme.onPrimary, scheme.onSurface),
        iconColor: _onOff(scheme.onPrimary, scheme.onSurface),
        textStyle: WidgetStatePropertyAll(
          font.copyWith(
            fontSize: AppTextSize.label,
            fontWeight: FontWeight.w500,
          ),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outline)),
        shape: WidgetStatePropertyAll(corners),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    toggleButtonsTheme: ToggleButtonsThemeData(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      color: scheme.onSurface,
      selectedColor: scheme.onPrimary,
      fillColor: scheme.primary,
      borderColor: scheme.outline,
      selectedBorderColor: scheme.outline,
      borderRadius: BorderRadius.circular(AppRadius.sm),
    ),
  );
}

T _pick<T>(Set<WidgetState> states, T on, T off) =>
    states.contains(WidgetState.selected) ? on : off;

/// [on] when selected, else [off]; half strength when disabled.
WidgetStateProperty<Color?> _onOff(Color on, Color off) =>
    WidgetStateProperty.resolveWith((states) => _resolve(states, on, off));

Color _resolve(Set<WidgetState> states, Color on, Color off) {
  final color = _pick(states, on, off);
  return states.contains(WidgetState.disabled)
      ? color.withValues(alpha: color.a / 2)
      : color;
}

class _OnOffColor extends WidgetStateColor {
  _OnOffColor(this.on, this.off) : super(off.toARGB32());

  final Color on;
  final Color off;

  @override
  Color resolve(Set<WidgetState> states) => _resolve(states, on, off);
}

class _OnOffSide extends WidgetStateBorderSide {
  const _OnOffSide(this.on, this.off);

  final Color on;
  final Color off;

  @override
  BorderSide resolve(Set<WidgetState> states) =>
      focusRing(states) ?? BorderSide(color: _resolve(states, on, off));
}

/// Corners whose line lies inside the size of the control.
///
/// Flutter puts the line around a chip's 32 px, which made it 34 high while
/// buttons and the chips on the web are 32 with their line.
class _LineInside extends RoundedRectangleBorder {
  const _LineInside({super.side, super.borderRadius});

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  // A chip puts its own line on the shape and keeps what this returns.
  @override
  _LineInside copyWith({
    BorderSide? side,
    BorderRadiusGeometry? borderRadius,
  }) => _LineInside(
    side: side ?? this.side,
    borderRadius: borderRadius ?? this.borderRadius,
  );
}
