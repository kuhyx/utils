import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sickdays_picker/sickdays_picker.dart';

import 'support.dart';

void main() {
  const day = Day(2026, 10, 22);
  late Home home;
  late List<SickDay?> saved;

  setUp(() {
    home = Home();
    saved = [];
  });

  Future<void> open(WidgetTester tester, [Day shown = day]) async {
    await tester.pumpWidget(
      themed(KeepPanel(day: shown, writer: home.writer, onSaved: saved.add)),
    );
    await tester.settle();
  }

  bool isOn(WidgetTester tester, Locker locker) => tester
      .widget<Checkbox>(find.byKey(ValueKey('keep-${locker.name}')))
      .value!;

  testWidgets('marks a normal day with the lockers that stay', (tester) async {
    await open(tester);
    for (final locker in Locker.values) {
      expect(isOn(tester, locker), isFalse, reason: locker.name);
    }
    await tester.tapKey('keep-book');
    await tester.tapKey('mark');
    expect(saved.single?.isSick, isTrue);
    expect(saved.single?.keep, {Locker.book});
    final kept = await tester.runAsync(() => home.days.keptLockers(day));
    expect(kept, {Locker.book});
  });

  testWidgets('changes the lockers of a sick day, then clears it', (
    tester,
  ) async {
    await tester.runAsync(() => home.days.add(day, keep: {Locker.diet}));
    await open(tester);
    expect(isOn(tester, Locker.diet), isTrue);
    await tester.tapKey('keep-diet');
    await tester.tapKey('keep-focus');
    await tester.tapKey('save');
    expect(saved.single?.keep, {Locker.focus});
    await tester.tapKey('clear');
    expect(saved.last?.isSick, isFalse);
  });

  testWidgets('an unchanged save writes nothing', (tester) async {
    await tester.runAsync(() => home.days.add(day, keep: {Locker.diet}));
    final before = home.writes;
    await open(tester);
    await tester.tapKey('save');
    expect(saved, [null]);
    expect(home.writes, before);
  });

  testWidgets('a past, a free and an uncheckable day have no buttons', (
    tester,
  ) async {
    Future<void> refuses(Day shown, DayBlock block) async {
      await tester.pumpWidget(const SizedBox());
      await open(tester, shown);
      expect(find.byIcon(block.icon), findsOneWidget, reason: block.name);
      expect(find.byKey(const ValueKey('mark')), findsNothing);
      expect(
        tester.widget<Checkbox>(find.byType(Checkbox).first).onChanged,
        isNull,
        reason: block.name,
      );
    }

    await refuses(const Day(2026, 10, 19), DayBlock.past);
    home.free = {day};
    await refuses(day, DayBlock.free);
    home.free = null;
    await refuses(day, DayBlock.unavailable);
  });

  testWidgets('each reason holds WCAG AAA in both themes', (tester) async {
    for (final theme in [buildLightTheme(), buildDarkTheme()]) {
      for (final block in DayBlock.values) {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: theme,
            home: Scaffold(
              body: Builder(
                builder: (context) => Icon(
                  block.icon,
                  color: block.colorIn(context),
                  semanticLabel: block.name,
                ),
              ),
            ),
          ),
        );
        await expectWcagAaa(tester);
      }
    }
  });

  testWidgets('a sick day on a free day can still be cleared', (tester) async {
    await tester.runAsync(() => home.days.add(day));
    home.free = {day};
    await open(tester);
    await tester.tapKey('clear');
    expect(saved.single?.isSick, isFalse);
  });

  testWidgets('a write during a sync shows the hourglass', (tester) async {
    home.network = Completer();
    await open(tester);
    await tester.tapKey('mark');
    expect(saved, hasLength(1));
    await tester.tapKey('mark');
    expect(find.byIcon(DayBlock.busy.icon), findsOneWidget);
    expect(saved, hasLength(1));
    home.network.complete();
  });

  testWidgets('another day shows its own boxes', (tester) async {
    await tester.runAsync(() => home.days.add(day, keep: {Locker.diet}));
    await open(tester);
    await open(tester, const Day(2026, 10, 23));
    expect(isOn(tester, Locker.diet), isFalse);
    expect(find.text('2026-10-23'), findsOneWidget);
  });
}
