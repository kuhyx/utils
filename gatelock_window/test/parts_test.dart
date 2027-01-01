import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  group('the density', () {
    test('is smaller on a low monitor only', () {
      expect(densityOf(767, {}), 0.7);
      expect(densityOf(768, {}), 1);
    });

    test('can be set, but not to nonsense', () {
      expect(densityOf(600, {densityVariable: '1.5'}), 1.5);
      for (final bad in ['', 'x', '0', '-1', 'NaN', 'Infinity']) {
        expect(densityOf(1080, {densityVariable: bad}), 1);
      }
    });

    test('scales type and space, never to nothing', () {
      const small = GateTheme(0.7);
      expect(small.display(Colors.white).fontSize, 22);
      expect(small.caption(Colors.white).fontSize, 11);
      expect(small.xs, 3);
      const tiny = GateTheme(0.01);
      expect(tiny.xxl, 2);
    });

    test('has all its steps in order', () {
      const theme = GateTheme();
      final types = [
        theme.caption(Colors.white),
        theme.label(Colors.white),
        theme.body(Colors.white, bold: true),
        theme.subtitle(Colors.white),
        theme.title(Colors.white),
        theme.display(Colors.white),
      ];
      expect([for (final one in types) one.fontSize], [12, 14, 16, 20, 24, 32]);
      expect(types[2].fontWeight, FontWeight.bold);
      expect(
        [theme.xs, theme.sm, theme.md, theme.lg, theme.xl, theme.xxl],
        [4, 8, 16, 24, 32, 48],
      );
    });
  });

  test('the zoom makes a big monitor look like 1080p, not a small one', () {
    Area of(int width, int height) =>
        (left: 0, top: 0, width: width, height: height);
    expect(zoomOf(of(3840, 2160), {}), 2);
    expect(zoomOf(of(2560, 1440), {}), closeTo(1.333, 0.001));
    for (final (width, height) in [(1920, 1080), (1366, 768), (800, 600)]) {
      expect(zoomOf(of(width, height), {}), 1);
    }
    // The narrow side counts: a wide or an upright monitor must not overflow.
    expect(zoomOf(of(3840, 1080), {}), 1);
    expect(zoomOf(of(1440, 2560), {}), 1);
    expect(zoomOf(of(3840, 2160), {densityVariable: '1.5'}), 1);
    expect(zoomOf(of(3840, 2160), {densityVariable: 'x'}), 2);
  });

  test('the strip is at the top right of its monitor', () {
    const theme = GateTheme();
    final one = stripArea(small, const StripContent('a'), theme);
    expect(one.width, 560);
    expect(one.left + one.width + 21, 3840 + 2560);
    expect(one.top, 21);
    final more = stripArea(small, const StripContent('a', ['b', 'c']), theme);
    expect(more.height, greaterThan(one.height));
  });

  group('the scroll view', () {
    final log = <String>[];
    setUp(log.clear);

    Future<ScrollPosition> open(
      WidgetTester tester,
      double height, {
      bool center = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GateScroll(
              name: 'DP-0',
              center: center,
              warn: log.add,
              child: Focus(
                autofocus: true,
                child: SizedBox(
                  key: const Key('in'),
                  width: 50,
                  height: height,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.state<ScrollableState>(find.byType(Scrollable)).position;
    }

    testWidgets('leaves what fits alone', (tester) async {
      final at = await open(tester, 100);
      expect(at.maxScrollExtent, 0);
      expect(tester.getTopLeft(find.byKey(const Key('in'))).dy, 0);
      expect(log, isEmpty);
      await open(tester, 100, center: true);
      expect(tester.getCenter(find.byKey(const Key('in'))).dy, 300);
    });

    testWidgets('reaches the rest by the keys, and says so', (tester) async {
      final at = await open(tester, 1500);
      expect(log.single, contains('DP-0 is 900 px too tall'));
      for (final (key, pixels) in [
        (LogicalKeyboardKey.pageDown, 600),
        (LogicalKeyboardKey.pageDown, 900),
        (LogicalKeyboardKey.pageUp, 300),
        (LogicalKeyboardKey.home, 0),
        (LogicalKeyboardKey.end, 900),
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(at.pixels, pixels);
      }
    });

    testWidgets('a scroll view inside is not counted', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GateScroll(
            warn: log.add,
            child: const SizedBox(
              height: 100,
              child: SingleChildScrollView(child: SizedBox(height: 900)),
            ),
          ),
        ),
      );
      expect(log, isEmpty);
    });
  });
}
