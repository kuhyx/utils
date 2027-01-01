import 'dart:async';
import 'dart:ui';

import 'package:design_system/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sickdays_picker/sickdays_picker.dart';

import 'support.dart';

void main() {
  late Home home;

  setUp(() => home = Home());

  Future<void> open(WidgetTester tester, {Size size = const Size(760, 680)}) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester
        .pumpWidget(PickerApp(writer: home.writer))
        .then((_) => tester.settle());
  }

  testWidgets('marks a day, then lists it with what it keeps', (tester) async {
    await open(tester);
    expect(find.text('2026-10'), findsOneWidget);
    await tester.tapKey('day-2026-10-22');
    await tester.tapKey('keep-alarm');
    await tester.tapKey('mark');
    expect(find.byType(KeepPanel), findsNothing);
    expect(find.byIcon(Icons.check), findsOneWidget);
    final row = find.byKey(const ValueKey('ahead-2026-10-22'));
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.alarm)),
      findsOneWidget,
    );
  });

  testWidgets('a past day cannot be picked, today can', (tester) async {
    await open(tester);
    await tester.tapKey('day-2026-10-19');
    expect(find.byType(KeepPanel), findsNothing);
    await tester.tapKey('day-2026-10-20');
    expect(find.byType(KeepPanel), findsOneWidget);
  });

  testWidgets('a free day shows no entry, a sick one opens', (tester) async {
    const both = Day(2026, 10, 23);
    await tester.runAsync(() => home.days.add(both));
    home.free = {both, const Day(2026, 10, 22)};
    await open(tester);
    await tester.tapKey('day-2026-10-22');
    expect(find.byType(KeepPanel), findsNothing);
    expect(find.byIcon(DayBlock.free.icon), findsOneWidget);
    await tester.tapKey('day-2026-10-23');
    expect(find.byType(KeepPanel), findsOneWidget);
    expect(find.byIcon(DayBlock.free.icon), findsNothing);
  });

  testWidgets('the months go from January to December next year', (
    tester,
  ) async {
    await open(tester);
    Future<int> steps(IconData icon) async {
      for (var count = 0; ; count++) {
        final button = find.widgetWithIcon(IconButton, icon);
        if (tester.widget<IconButton>(button).onPressed == null) return count;
        await tester.tap(button);
        await tester.pump();
      }
    }

    expect(await steps(Icons.chevron_left), 9);
    expect(find.text('2026-01'), findsOneWidget);
    expect(await steps(Icons.chevron_right), 23);
    expect(find.text('2027-12'), findsOneWidget);
    await tester.settle();
  });

  testWidgets('a narrow window puts the panel under the month', (tester) async {
    await open(tester, size: const Size(420, 900));
    await tester.tapKey('day-2026-10-22');
    expect(
      tester.getTopLeft(find.byType(KeepPanel)).dy,
      greaterThan(
        tester.getBottomLeft(find.byKey(const ValueKey('day-2026-10-31'))).dy,
      ),
    );
  });

  testWidgets('Escape asks to close, also after a click', (tester) async {
    var closed = 0;
    await tester.pumpWidget(
      PickerApp(writer: home.writer, onClose: () => closed++),
    );
    await tester.settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 1);
    await tester.tapKey('day-2026-10-22');
    await tester.tapKey('cancel');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 2);
  });

  testWidgets('closing waits for the sync', (tester) async {
    home.network = Completer();
    await open(tester);
    await tester.tapKey('day-2026-10-22');
    await tester.tapKey('mark');
    AppExitResponse? answer;
    unawaited(
      tester.binding.handleRequestAppExit().then((found) => answer = found),
    );
    await tester.settle();
    expect(answer, isNull);
    expect(find.byIcon(DayBlock.busy.icon), findsOneWidget);
    home.network.complete();
    await tester.settle();
    expect(answer, AppExitResponse.exit);
  });

  testWidgets('no words on the window', (tester) async {
    await tester.runAsync(
      () => home.days.add(const Day(2026, 10, 21), keep: Locker.values.toSet()),
    );
    await open(tester);
    await tester.tapKey('day-2026-10-21');
    final texts = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((text) => text.text.toPlainText())
        // An icon is a glyph of the private use area.
        .where((text) => text.runes.every((rune) => rune < 0xE000));
    expect(texts, isNotEmpty);
    expect(texts, everyElement(matches(RegExp(r'^[0-9-]+$'))));
  });

  testWidgets('holds WCAG 2.2 AAA', (tester) async {
    await open(tester);
    await expectWcagAaa(tester);
    await tester.tapKey('day-2026-10-22');
    await expectWcagAaa(tester);
  });
}
