/// Coloured spans in the track of a slider.
library;

import 'package:material_ui/material_ui.dart';

/// One span of an [AppSliderMarks], as shares of the track: 0 is its start and
/// 1 its end. A mark that ends where it starts is a point, and still in sight.
typedef AppSliderMark = ({double start, double end, Color color});

/// Paints [marks] into the track of the [Slider] in [child]: the parts of a
/// recording that are skipped, the chapters of a film.
///
/// The colours are data, not a look, so the app gives them.
class AppSliderMarks extends StatelessWidget {
  /// Creates the marks.
  const AppSliderMarks({required this.marks, required this.child, super.key});

  /// The spans, painted in this order.
  final List<AppSliderMark> marks;

  /// The slider.
  final Widget child;

  @override
  Widget build(BuildContext context) => SliderTheme(
    data: SliderTheme.of(context).copyWith(trackShape: _MarkedTrack(marks)),
    child: child,
  );
}

class _MarkedTrack extends RoundedRectSliderTrackShape {
  const _MarkedTrack(this.marks);

  final List<AppSliderMark> marks;

  static const double _point = 3;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    for (final mark in marks) {
      final start = mark.start.clamp(0, 1) * track.width;
      final wide = mark.end.clamp(0, 1) * track.width - start;
      final width = wide > _point ? wide : _point;
      final left = textDirection == TextDirection.ltr
          ? track.left + start
          : track.right - start - width;
      context.canvas.drawRect(
        Rect.fromLTWH(left, track.top, width, track.height),
        Paint()..color = mark.color,
      );
    }
  }
}
