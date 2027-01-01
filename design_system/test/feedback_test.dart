import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pumps a screen whose button calls [onPressed] with a context that has a
/// `ScaffoldMessenger` above it.
Future<void> _pumpMessengerScreen(
  WidgetTester tester,
  void Function(BuildContext context) onPressed,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildDarkTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => onPressed(context),
            child: const Text('go'),
          ),
        ),
      ),
    ),
  );
}

/// The colour that words or an icon font at [finder] are painted in.
Color? _colorOf(WidgetTester tester, Finder finder) => tester
    .widget<RichText>(
      find.descendant(of: finder, matching: find.byType(RichText)),
    )
    .text
    .style
    ?.color;

void _nothing() {}

/// How well [a] and [b] can be told apart, 1 to 21 (WCAG).
double _contrast(Color a, Color b) {
  final lights = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (lights.last + 0.05) / (lights.first + 0.05);
}

void main() {
  for (final (name, theme) in [
    ('light', buildLightTheme()),
    ('dark', buildDarkTheme()),
  ]) {
    testWidgets("a snack bar's action can be read, $name", (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: SnackBar(
              animation: AlwaysStoppedAnimation(1),
              content: Text('Deleted'),
              action: SnackBarAction(label: 'Undo', onPressed: _nothing),
            ),
          ),
        ),
      );
      final bar = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      final action = _colorOf(tester, find.text('Undo'))!;
      expect(_contrast(action, bar.color!), greaterThan(4.5));
    });
  }

  testWidgets('showMark shows an icon where showToast shows words', (
    tester,
  ) async {
    await _pumpMessengerScreen(tester, (context) {
      showMark(context, const Icon(Icons.check));
    });
    await tester.tap(find.text('go'));
    await tester.pump();

    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.backgroundColor, isNull);
    expect(snack.duration, const Duration(seconds: 3));
    expect(
      _colorOf(tester, find.byIcon(Icons.check)),
      buildDarkTheme().colorScheme.onInverseSurface,
    );
  });

  testWidgets('showMark with error looks and lasts like showError', (
    tester,
  ) async {
    await _pumpMessengerScreen(tester, (context) {
      showMark(
        context,
        const Row(children: [Icon(Icons.cloud_off), Text('3')]),
        error: true,
      );
    });
    await tester.tap(find.text('go'));
    await tester.pump();

    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.backgroundColor, AppPalette.danger);
    expect(snack.duration, const Duration(seconds: 5));
    expect(_colorOf(tester, find.byIcon(Icons.cloud_off)), AppPalette.onFill);
    expect(_colorOf(tester, find.text('3')), AppPalette.onFill);
  });

  testWidgets('showToast displays the message', (tester) async {
    await _pumpMessengerScreen(tester, (context) {
      showToast(context, 'Saved');
    });
    await tester.tap(find.text('go'));
    await tester.pump();
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('showToast leaves the background unstyled', (tester) async {
    await _pumpMessengerScreen(tester, (context) {
      showToast(context, 'Saved');
    });
    await tester.tap(find.text('go'));
    await tester.pump();
    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.backgroundColor, isNull);
    expect(snack.duration, const Duration(seconds: 3));
  });

  testWidgets('showError uses the danger hue and stays up longer', (
    tester,
  ) async {
    await _pumpMessengerScreen(tester, (context) {
      showError(context, 'Sync failed');
    });
    await tester.tap(find.text('go'));
    await tester.pump();

    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.backgroundColor, AppPalette.danger);
    expect(snack.duration, const Duration(seconds: 5));

    expect(_colorOf(tester, find.text('Sync failed')), AppPalette.onFill);
  });

  testWidgets('both float and use the shared radius', (tester) async {
    await _pumpMessengerScreen(tester, (context) {
      showToast(context, 'Saved');
    });
    await tester.tap(find.text('go'));
    await tester.pump();

    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.behavior, SnackBarBehavior.floating);
    expect(
      (snack.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(AppRadius.sm),
    );
  });

  testWidgets('a second message replaces the first rather than queueing', (
    tester,
  ) async {
    await _pumpMessengerScreen(tester, (context) {
      showToast(context, 'First');
      showToast(context, 'Second');
    });
    await tester.tap(find.text('go'));
    await tester.pump();

    expect(find.text('First'), findsNothing);
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('a bar with a button does its work and leaves by itself', (
    tester,
  ) async {
    var undone = 0;
    for (final show in [showToast, showError]) {
      await _pumpMessengerScreen(
        tester,
        (context) => show(
          context,
          'Deleted',
          action: (label: 'Undo', onPressed: () => undone++),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Deleted'), findsNothing);
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.text('Deleted'), findsNothing);
    }
    expect(undone, 2);
  });

  testWidgets('a mark can have one icon button', (tester) async {
    final semantics = tester.ensureSemantics();
    var picked = 0;
    for (final error in [false, true]) {
      await _pumpMessengerScreen(
        tester,
        (context) => showMark(
          context,
          const Icon(Icons.cloud_off),
          error: error,
          action: (
            icon: Icons.replay,
            label: 'Pick again',
            onPressed: () => picked++,
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 6));
      expect(find.bySemanticsLabel('Pick again'), findsOneWidget);
      // One node with the name and the tap: a screen reader stops on it once.
      expect(
        tester.getSemantics(find.byType(IconButton)),
        isSemantics(label: 'Pick again', isButton: true, hasTapAction: true),
      );
      await tester.tap(find.byIcon(Icons.replay));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.cloud_off), findsNothing);
    }
    expect(picked, 2);
    semantics.dispose();
  });

  testWidgets('a change of theme while a bar is up leaves it readable', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    for (final error in [false, true]) {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showMark(
                  context,
                  const Text('Saved'),
                  error: error,
                  action: (icon: Icons.undo, label: 'Undo', onPressed: () {}),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump(const Duration(seconds: 1));
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pump();
      // The theme turns first, and then the button by itself.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final bar = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      for (final part in [find.text('Saved'), find.byIcon(Icons.undo)]) {
        expect(
          _contrast(_colorOf(tester, part)!, bar.color!),
          greaterThanOrEqualTo(7),
          reason: '$part, error: $error',
        );
      }
      await tester.pumpAndSettle(const Duration(seconds: 9));
    }
  });

  testWidgets('says nothing once its screen is gone', (tester) async {
    late BuildContext gone;
    await _pumpMessengerScreen(tester, (context) => gone = context);
    await tester.tap(find.text('go'));
    await tester.pumpWidget(const SizedBox());
    expect(showToast(gone, 'Saved'), isNull);
    expect(
      showMark(
        gone,
        const Icon(Icons.check),
        action: (icon: Icons.replay, label: 'Again', onPressed: () {}),
      ),
      isNull,
    );
  });

  testWidgets('returns null instead of throwing with no messenger above', (
    tester,
  ) async {
    ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? toast;
    ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? error;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (context) {
            toast = showToast(context, 'Saved');
            error = showError(context, 'Broke');
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(toast, isNull);
    expect(error, isNull);
  });
}
