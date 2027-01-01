/// The type and the space of a lock, by the height of its monitor. The colours
/// are the design system's.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:gatelock/gatelock.dart';

/// Set to a number, it is the scale of every monitor: [densityOf] gives it, and
/// [zoomOf] adds nothing.
const densityVariable = 'GATELOCK_UI_DENSITY';

/// How much smaller everything gets on a monitor of [height] pixels. Every
/// screen of every app fits in 768.
double densityOf(num height, [Map<String, String>? environment]) =>
    _forced(environment) ?? (height < 768 ? 0.7 : 1);

/// How many pixels of a monitor of [area] make one unit of its surface: 2 on
/// 3840x2160, and never less than 1. So a surface is as big to the eye there as
/// on 1920x1080.
double zoomOf(Area area, [Map<String, String>? environment]) =>
    _forced(environment) != null
    ? 1
    : max(1, min(area.width / 1920, area.height / 1080));

double? _forced(Map<String, String>? environment) {
  final forced = (environment ?? Platform.environment)[densityVariable];
  final scale = double.tryParse(forced ?? '');
  return scale != null && scale.isFinite && scale > 0 ? scale : null;
}

/// Draws [child] with [zoom] of its parent's units to one of its own, over all
/// the room there is.
class Zoomed extends StatelessWidget {
  /// Draws [child] bigger by [zoom].
  const new({required this.zoom, required this.child, super.key});

  /// How much bigger.
  final double zoom;

  /// What is drawn.
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    child: LayoutBuilder(
      builder: (context, room) => FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(size: room.biggest / zoom, child: child),
      ),
    ),
  );
}

/// The sizes on one monitor.
class GateTheme {
  /// Sizes by [density], from [densityOf].
  const new([this.density = 1]);

  /// The scale; 1 is the full size.
  final double density;

  TextStyle _type(double size, Color color, {bool bold = false}) => TextStyle(
    fontFamily: 'Arial',
    // Else the arrows come from the colour emoji font.
    fontFamilyFallback: const ['DejaVu Sans', 'DejaVuSansMono'],
    fontSize: max(11, (size * density).roundToDouble()),
    fontWeight: bold ? FontWeight.bold : FontWeight.normal,
    color: color,
    decoration: TextDecoration.none,
  );

  double _space(double size) => max(2, (size * density).roundToDouble());

  /// 32 px.
  TextStyle display(Color color, {bool bold = false}) =>
      _type(32, color, bold: bold);

  /// 24 px.
  TextStyle title(Color color, {bool bold = false}) =>
      _type(24, color, bold: bold);

  /// 20 px.
  TextStyle subtitle(Color color, {bool bold = false}) =>
      _type(20, color, bold: bold);

  /// 16 px, the ordinary text.
  TextStyle body(Color color, {bool bold = false}) =>
      _type(16, color, bold: bold);

  /// 14 px.
  TextStyle label(Color color, {bool bold = false}) =>
      _type(14, color, bold: bold);

  /// 12 px.
  TextStyle caption(Color color, {bool bold = false}) =>
      _type(12, color, bold: bold);

  /// 4 px.
  double get xs => _space(4);

  /// 8 px.
  double get sm => _space(8);

  /// 16 px.
  double get md => _space(16);

  /// 24 px.
  double get lg => _space(24);

  /// 32 px.
  double get xl => _space(32);

  /// 48 px.
  double get xxl => _space(48);
}
