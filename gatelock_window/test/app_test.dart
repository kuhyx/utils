import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:gatelock_window/src/demo_lock.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  void size(WidgetTester tester, Size size, {double ratio = 1}) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
  }

  group('two monitors', () {
    late WindowBench bench;
    final text = TextEditingController();

    Future<void> open(WidgetTester tester, {double ratio = 1}) async {
      size(tester, const Size(6400, 2160), ratio: ratio);
      text.clear();
      bench = WindowBench(over: FakeScreen()..on = [small, big]);
      await bench.window.open();
      await tester.pumpWidget(
        GateApp(
          window: bench.window,
          surface: (context, at) => Column(
            key: ValueKey('on-${at.monitor.name}'),
            children: [
              TextField(controller: text, autofocus: at.first),
              FilledButton(
                onPressed: bench.window.close,
                child: Text(at.monitor.name),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
    }

    Finder on(Monitor monitor) => find.byKey(ValueKey('on-${monitor.name}'));

    bool keysOn(Monitor monitor) => find
        .descendant(
          of: on(monitor),
          matching: find.byElementPredicate(
            (element) => FocusManager.instance.primaryFocus?.context == element,
          ),
        )
        .evaluate()
        .isNotEmpty;

    testWidgets('each has a surface at its place', (tester) async {
      await open(tester);
      expect(tester.getTopLeft(on(small)).dx, greaterThanOrEqualTo(3840));
      expect(tester.getRect(on(big)).width, 3840);
      expect(tester.getRect(on(small)).width, closeTo(2560, 0.01));
    });

    testWidgets('each is laid out for 1080p, and drawn bigger', (tester) async {
      await open(tester);
      for (final monitor in [big, small]) {
        expect(tester.getSize(on(monitor)).width, closeTo(1920, 0.01));
      }
      double tall(Monitor monitor) => tester
          .getRect(find.widgetWithText(FilledButton, monitor.name))
          .height;
      expect(tall(big) / tall(small), closeTo(1.5, 0.01));
    });

    testWidgets('X pixels are turned into units of Flutter', (tester) async {
      await open(tester, ratio: 2);
      expect(tester.getRect(on(big)).width, 1920);
    });

    testWidgets('the primary one has the keys; both show it', (tester) async {
      await open(tester);
      expect(keysOn(big), isTrue);
      tester.testTextInput.enterText('kot');
      await tester.pump();
      expect(find.text('kot'), findsNWidgets(2));
    });

    testWidgets('Tab stays on the monitor', (tester) async {
      await open(tester);
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(keysOn(big), isTrue);
      }
    });

    testWidgets('unplugged, its keys go to the other one', (tester) async {
      await open(tester);
      bench.screen.on = [small];
      bench.tick(beatPause);
      await tester.pump();
      await tester.pump();
      expect(on(big), findsNothing);
      expect(keysOn(small), isTrue);
      bench.screen.on = [small, big];
      bench.tick(beatPause);
      await tester.pump();
      await tester.pump();
      expect(on(big), findsOneWidget);
      // Its field asks for the keys as at the start.
      expect(keysOn(big), isTrue);
    });

    testWidgets('a button on any monitor ends the lock', (tester) async {
      await open(tester);
      await tester.tap(find.text(small.name));
      await tester.pumpAndSettle();
      expect(bench.screen.shown, isFalse);
    });

    testWidgets('no monitor is no crash', (tester) async {
      await open(tester);
      bench.screen.on = [];
      bench.tick(beatPause);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('an app draws its own strip, and its buttons work', (
    tester,
  ) async {
    final bench = WindowBench();
    await bench.window.open(down: true);
    var presses = 0;
    bench.window.showStrip(
      () => StripContent.drawn((
        size: (theme) => Size(200, theme.sm + AppButtonSize.touch),
        build: (_, _) => Center(
          child: OutlinedButton(
            onPressed: () => presses++,
            child: const Icon(Icons.undo, semanticLabel: 'Back'),
          ),
        ),
      )),
    );
    final area = bench.screen.strip!;
    // FakeScreen has a 4K monitor.
    expect(area.width, 400);
    size(tester, Size(area.width.toDouble(), area.height.toDouble()));
    await tester.pumpWidget(
      GateApp(window: bench.window, surface: (_, _) => const SizedBox()),
    );
    await tester.tap(find.byType(OutlinedButton));
    expect(presses, 1);
    await expectWcagAaa(tester, reflow: false);
  });

  testWidgets('the strip fits the place it asks for', (tester) async {
    final bench = WindowBench();
    await bench.window.open(down: true);
    const content = StripContent('Study', ['5:00', 'two', 'three', 'four']);
    bench.window.showStrip(() => content);
    final area = bench.screen.strip!;
    size(tester, Size(area.width.toDouble(), area.height.toDouble()));
    await tester.pumpWidget(
      GateApp(window: bench.window, surface: (_, _) => const SizedBox()),
    );
    expect(find.text('Study'), findsOneWidget);
    expect(find.text('three'), findsOneWidget);
    expect(find.text('four'), findsNothing);
    final last = tester.getRect(find.text('three'));
    expect(last.bottom, lessThanOrEqualTo(area.height));
    // FakeScreen has a 4K monitor: twice the line of 12 px.
    expect(last.height, greaterThanOrEqualTo(24));
    await expectWcagAaa(tester, reflow: false);
  });

  group('the demo', () {
    test('reads its command line', () {
      final all = DemoOptions.parse([
        'a',
        '7',
        '--hard',
        '--stuck-close',
        '--credit',
        'f',
      ]);
      expect((all.app, all.rank, all.credit), ('a', 7, 'f'));
      expect(all.hard && all.stuckClose, isTrue);
      expect(DemoLock.policyOf(all).kind, GrabKind.global);
      final plain = DemoOptions.parse(['a', '7']);
      expect(DemoLock.policyOf(plain).kind, GrabKind.none);
      for (final wrong in [
        <String>[],
        ['a'],
        ['a', 'x'],
        ['a', '7', '--credit'],
      ]) {
        expect(() => DemoOptions.parse(wrong), throwsFormatException);
      }
    });

    testWidgets('fits a small monitor', (tester) async {
      const laptop = (
        name: 'eDP-1',
        area: (left: 0, top: 0, width: 1366, height: 768),
        primary: true,
      );
      size(tester, const Size(1366, 768));
      final bench = WindowBench(over: FakeScreen()..on = [laptop]);
      final lock = DemoLock(
        DemoOptions.parse(['demo', '7']),
        screen: bench.screen,
        say: (_) {},
        arbiter: bench.arbiter,
      );
      await lock.window.open(wait: false);
      await tester.pumpWidget(lock.app);
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scroll.position.maxScrollExtent, 0);
      await lock.window.close();
    });
  });
}
