import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _green = Color(0xFF00D400);
const _pink = Color(0xFFFF1684);

Future<Rect> pump(
  WidgetTester tester, {
  TextDirection direction = TextDirection.ltr,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildDarkTheme(),
      home: Scaffold(
        body: Directionality(
          textDirection: direction,
          child: AppSlider(
            value: 0.1,
            onChanged: (_) {},
            marks: const [
              (start: 0.25, end: 0.5, color: _green),
              (start: 0.75, end: 0.75, color: _pink),
              // Past the end, as when the length came out short.
              (start: 0.875, end: 1.5, color: _green),
            ],
          ),
        ),
      ),
    ),
  );
  final box = tester.renderObject<RenderBox>(find.byType(Slider));
  final theme = SliderTheme.of(tester.element(find.byType(Slider)));
  return theme.trackShape!.getPreferredRect(
    parentBox: box,
    // A slider fills these two in by itself.
    sliderTheme: theme.copyWith(
      overlayShape: const RoundSliderOverlayShape(),
      thumbShape: theme.thumbShape ?? const RoundSliderThumbShape(),
    ),
    isEnabled: true,
  );
}

void main() {
  testWidgets('spans and points lie in the track of the slider', (
    tester,
  ) async {
    final track = await pump(tester);
    Rect at(double share, double width) => Rect.fromLTWH(
      track.left + share * track.width,
      track.top,
      width,
      track.height,
    );
    expect(track.height, 4);
    expect(
      find.byType(Slider),
      paints
        ..rect(rect: at(0.25, track.width / 4), color: _green)
        ..rect(rect: at(0.75, 3), color: _pink)
        ..rect(rect: at(0.875, track.width / 8), color: _green),
    );
  });

  testWidgets('right to left, a mark counts from the right', (tester) async {
    final track = await pump(tester, direction: TextDirection.rtl);
    expect(
      find.byType(Slider),
      paints..rect(
        rect: Rect.fromLTWH(
          track.left + track.width / 2,
          track.top,
          track.width / 4,
          track.height,
        ),
        color: _green,
      ),
    );
  });

  testWidgets('without marks it is the plain slider', (tester) async {
    double? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: AppSlider(
            value: 2,
            max: 4,
            divisions: 4,
            onChanged: (value) => picked = value,
          ),
        ),
      ),
    );
    final theme = SliderTheme.of(tester.element(find.byType(Slider)));
    expect(theme.trackShape, isNull);
    await tester.tapAt(tester.getCenter(find.byType(Slider)));
    await tester.drag(find.byType(Slider), const Offset(800, 0));
    expect(picked, 4);
  });
}
