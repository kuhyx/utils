import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pumps a screen with one button that opens the confirmation and records
/// whatever it returned.
Future<List<bool?>> _pumpConfirm(
  WidgetTester tester, {
  String confirmLabel = 'Delete',
  String cancelLabel = 'Cancel',
  Duration wait = Duration.zero,
}) async {
  final results = <bool?>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: buildDarkTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              results.add(
                await confirmDestructive(
                  context,
                  title: 'Delete note?',
                  message: 'This cannot be undone.',
                  confirmLabel: confirmLabel,
                  cancelLabel: cancelLabel,
                  wait: wait,
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  if (wait == Duration.zero) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
  return results;
}

void main() {
  testWidgets('shows the title and message', (tester) async {
    await _pumpConfirm(tester);
    expect(find.text('Delete note?'), findsOneWidget);
    expect(find.text('This cannot be undone.'), findsOneWidget);
  });

  testWidgets('returns true when the destructive action is chosen', (
    tester,
  ) async {
    final results = await _pumpConfirm(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testWidgets('returns false when cancelled', (tester) async {
    final results = await _pumpConfirm(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(results, [false]);
  });

  testWidgets('Escape dismisses as a refusal', (tester) async {
    final results = await _pumpConfirm(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(results, [false]);
  });

  testWidgets('a barrier dismissal counts as a refusal, not a null', (
    tester,
  ) async {
    final results = await _pumpConfirm(tester);
    // Tap the barrier, well outside the dialog.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(results, [false]);
  });

  testWidgets('autofocuses Cancel so a reflexive Return is safe', (
    tester,
  ) async {
    final results = await _pumpConfirm(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(results, [false], reason: 'Return must not delete');
  });

  testWidgets('fills the destructive action with the danger color', (
    tester,
  ) async {
    await _pumpConfirm(tester);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Delete'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.style?.backgroundColor?.resolve({}), AppPalette.danger);
    expect(button.style?.foregroundColor?.resolve({}), AppPalette.onFill);
  });

  testWidgets('honours custom labels', (tester) async {
    final results = await _pumpConfirm(
      tester,
      confirmLabel: 'Discard',
      cancelLabel: 'Keep',
    );
    expect(find.text('Discard'), findsOneWidget);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(results, [false]);
  });

  testWidgets('without a wait there is no bar', (tester) async {
    await _pumpConfirm(tester);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  for (final still in [false, true]) {
    testWidgets('a wait keeps the button off until the bar is full'
        '${still ? ', animations off too' : ''}', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: still);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final results = await _pumpConfirm(
        tester,
        wait: const Duration(seconds: 3),
      );
      double bar() => tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value!;
      final delete = find.widgetWithText(FilledButton, 'Delete');
      expect(bar(), inExclusiveRange(0, 0.5));
      await tester.tap(delete);
      await tester.pump(const Duration(seconds: 1));
      expect(results, isEmpty);
      expect(tester.widget<FilledButton>(delete).onPressed, isNull);
      await tester.pumpAndSettle();
      expect(bar(), 1);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(results, [true]);
    });
  }

  testWidgets('a wait can be left at once', (tester) async {
    final results = await _pumpConfirm(
      tester,
      wait: const Duration(seconds: 3),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(results, [false]);
  });
}
