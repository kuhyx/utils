import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: buildDarkTheme(),
    home: Scaffold(body: Center(child: child)),
  ),
);

double? _done(WidgetTester tester) => tester
    .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
    .value;

void main() {
  test('a time reads like a person says it', () {
    expect(waitTime(const Duration(seconds: 7)), '7 s');
    expect(waitTime(const Duration(minutes: 2, seconds: 5)), '2 min 5 s');
    expect(waitTime(const Duration(seconds: -3)), '0 s');
  });

  testWidgets('beneath the bar are the step, its time and the whole time', (
    tester,
  ) async {
    const steps = ['Read', 'Sort', 'Save', 'Show'];
    await _pump(tester, const AppProgress(steps: steps));
    expect(_done(tester), 0);
    expect(find.text('1/4 Read'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('3 s / 3 s'), findsOneWidget);
    await _pump(tester, const AppProgress(steps: steps, at: 1));
    await tester.pump(const Duration(seconds: 2));
    expect(_done(tester), 0.25);
    expect(find.text('2/4 Sort'), findsOneWidget);
    expect(find.text('2 s / 5 s'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('2/4 Sort')).dy,
      greaterThan(tester.getTopLeft(find.byType(LinearProgressIndicator)).dy),
    );
    await _pump(tester, const AppProgress(steps: steps, at: 1, value: 0.4));
    expect(_done(tester), 0.4);
  });

  testWidgets('without steps it moves and says how long it takes', (
    tester,
  ) async {
    await _pump(tester, const AppProgress(semanticsLabel: 'Loading'));
    await tester.pump(const Duration(seconds: 61));
    expect(_done(tester), isNull);
    expect(find.text('1 min 1 s'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    expect(
      tester.getSize(find.byType(AppProgress)).width,
      AppProgress.maxWidth,
    );
  });

  testWidgets('the small one is a thin bar, also in a square box', (
    tester,
  ) async {
    await _pump(
      tester,
      const SizedBox.square(dimension: 20, child: AppProgress.small()),
    );
    expect(tester.getSize(find.byType(LinearProgressIndicator)).height, 4);
    await _pump(
      tester,
      FilledButton(
        onPressed: () {},
        child: const AppProgress.small(value: 0.5),
      ),
    );
    expect(
      tester.getSize(find.byType(LinearProgressIndicator)),
      const Size(AppProgress.smallWidth, 4),
    );
    expect(find.byType(Text), findsNothing);
  });

  // A button takes over the role of what is in it: with the role of a progress
  // bar it is no button any more, and on the web it loses its id.
  for (final value in [null, 0.5]) {
    testWidgets('a button that shows a wait of $value stays a button', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        FilledButton(onPressed: () {}, child: const Text('Save')),
      );
      // The node itself changes with the button: its data is what was.
      final idle = tester.getSemantics(find.byType(FilledButton));
      final (id, role) = (idle.id, idle.getSemanticsData().role);
      await _pump(
        tester,
        FilledButton(
          onPressed: () {},
          child: AppProgress.small(value: value),
        ),
      );
      final busy = tester.getSemantics(find.byType(FilledButton));
      expect(busy.id, id);
      expect(busy.getSemanticsData().role, role);
      expect(
        busy,
        isSemantics(isButton: true, hasTapAction: true, label: 'Busy'),
      );
      expect(busy.value, value == null ? '' : '50%');
      semantics.dispose();
    });
  }
}
