/// The slider, and the spans of colour its track may carry.
library;

import 'package:material_ui/material_ui.dart';

/// One span in the track of an [AppSlider], as shares of it: 0 is its start and
/// 1 its end. A mark that ends where it starts is a point, and still in sight.
typedef AppSliderMark = ({double start, double end, Color color});

/// A [Slider] with [marks] painted into its track: the parts of a recording
/// that are skipped, the chapters of a film. Without marks it is the plain one.
///
/// The colours are data, not a look, so the app gives them.
class AppSlider extends StatelessWidget {
  /// Creates the slider; everything but [marks] is as in a [Slider].
  const AppSlider({
    required this.value,
    required this.onChanged,
    this.marks = const [],
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.semanticFormatterCallback,
    this.onChangeStart,
    this.onChangeEnd,
    super.key,
  });

  /// Where the thumb is, from [min] to [max].
  final double value;

  /// Called while the thumb moves; null: off.
  final ValueChanged<double>? onChanged;

  /// The spans, painted in this order.
  final List<AppSliderMark> marks;

  /// The value at the start of the track.
  final double min;

  /// The value at the end of the track.
  final double max;

  /// How many steps it has; null: it moves freely.
  final int? divisions;

  /// What the bubble over the thumb says.
  final String? label;

  /// What a screen reader says for a value.
  final SemanticFormatterCallback? semanticFormatterCallback;

  /// The finger took the thumb.
  final ValueChanged<double>? onChangeStart;

  /// The finger let go of the thumb.
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final slider = Slider(
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      label: label,
      semanticFormatterCallback: semanticFormatterCallback,
      onChanged: onChanged,
      onChangeStart: onChangeStart,
      onChangeEnd: onChangeEnd,
    );
    return marks.isEmpty
        ? slider
        : SliderTheme(
            data: SliderTheme.of(
              context,
            ).copyWith(trackShape: _MarkedTrack(marks)),
            child: slider,
          );
  }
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
