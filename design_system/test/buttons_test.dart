import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget button, {
    ThemeData? theme,
    TargetPlatform platform = TargetPlatform.android,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: (theme ?? buildDarkTheme()).copyWith(platform: platform),
      home: Scaffold(body: Center(child: button)),
    ),
  );

  Material surface(WidgetTester tester, Type type) => tester.widget<Material>(
    find.descendant(of: find.byType(type), matching: find.byType(Material)),
  );

  Size drawn(WidgetTester tester, Type type) => tester.getSize(
    find.descendant(of: find.byType(type), matching: find.byType(Material)),
  );

  Matcher corners(double radius) => isA<RoundedRectangleBorder>().having(
    (shape) => shape.borderRadius,
    'borderRadius',
    BorderRadius.circular(radius),
  );

  final emphases = <String, Widget Function(VoidCallback?)>{
    'FilledButton': (tap) =>
        FilledButton(onPressed: tap, child: const Text('Save')),
    'ElevatedButton': (tap) =>
        ElevatedButton(onPressed: tap, child: const Text('Save')),
    'OutlinedButton': (tap) =>
        OutlinedButton(onPressed: tap, child: const Text('Save')),
    'TextButton': (tap) =>
        TextButton(onPressed: tap, child: const Text('Save')),
  };

  for (final MapEntry(key: name, value: build) in emphases.entries) {
    for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
      testWidgets(
        '$name is 32 px high with an 8 px corner on ${platform.name}',
        (tester) async {
          final button = build(() {});
          await pump(tester, button, platform: platform);
          expect(
            drawn(tester, button.runtimeType).height,
            AppButtonSize.height,
          );
          // A finger still gets the full target.
          expect(
            tester.getSize(find.byWidget(button)).height,
            AppButtonSize.touch,
          );
          final material = surface(tester, button.runtimeType);
          expect(material.shape, corners(AppRadius.sm));
          expect(material.elevation, 0);
          expect(material.textStyle?.fontSize, AppTextSize.label);
          expect(material.textStyle?.fontFamily, 'Roboto');
        },
      );
    }
  }

  testWidgets('the raised button looks like the filled one', (tester) async {
    await pump(tester, emphases['ElevatedButton']!(() {}));
    final raised = surface(tester, ElevatedButton);
    await pump(tester, emphases['FilledButton']!(() {}));
    final filled = surface(tester, FilledButton);
    expect(raised.color, AppPalette.accent);
    expect(raised.color, filled.color);
    expect(raised.textStyle?.color, filled.textStyle?.color);
  });

  testWidgets('an icon button is 48 px square on a PC too', (tester) async {
    await pump(
      tester,
      IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
      platform: TargetPlatform.linux,
    );
    expect(drawn(tester, IconButton), const Size.square(AppButtonSize.touch));
    expect(surface(tester, IconButton).shape, corners(AppRadius.sm));
  });

  testWidgets('the floating button is flat and gold', (tester) async {
    await pump(
      tester,
      FloatingActionButton(onPressed: () {}, child: const Icon(Icons.add)),
    );
    final material = surface(tester, FloatingActionButton);
    expect(material.color, AppPalette.accent);
    expect(material.shape, corners(AppRadius.lg));
    expect(material.elevation, 0);
  });

  for (final tone in AppButtonTone.values) {
    testWidgets('${tone.name} colours the fill and the label', (tester) async {
      await pump(
        tester,
        FilledButton(
          style: AppButton.filled(tone),
          onPressed: () {},
          child: const Text('Go'),
        ),
      );
      final material = surface(tester, FilledButton);
      expect(material.color, tone.fill);
      expect(material.textStyle?.color, tone.onFill);
      expect(drawn(tester, FilledButton).height, AppButtonSize.height);
    });

    testWidgets('tinted ${tone.name} colours only the icon', (tester) async {
      await pump(
        tester,
        IconButton(
          style: AppButton.tinted(tone),
          onPressed: () {},
          icon: const Icon(Icons.stop),
        ),
      );
      expect(surface(tester, IconButton).color, Colors.transparent);
      final icon = tester.widget<RichText>(
        find.descendant(of: find.byType(Icon), matching: find.byType(RichText)),
      );
      expect(icon.text.style?.color, tone.ink);
    });

    testWidgets('tinted ${tone.name} holds AAA on a light page', (
      tester,
    ) async {
      if (tone == AppButtonTone.onImage) return;
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        IconButton(
          style: AppButton.tinted(tone),
          tooltip: 'Stop',
          onPressed: () {},
          icon: const Icon(Icons.stop),
        ),
        theme: buildLightTheme(),
      );
      await expectWcagAaa(tester);
      semantics.dispose();
    });
  }

  for (final theme in [buildLightTheme(), buildDarkTheme()]) {
    testWidgets('an icon button holds AAA on a white photo, '
        '${theme.brightness.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        ColoredBox(
          color: Colors.white,
          child: IconButton(
            style: AppButton.filled(AppButtonTone.onImage),
            tooltip: 'Back',
            onPressed: () {},
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        theme: theme,
      );
      await expectWcagAaa(tester);
      semantics.dispose();
    });
  }

  testWidgets('a disabled button is the same one at half strength', (
    tester,
  ) async {
    await pump(
      tester,
      FilledButton(
        style: AppButton.filled(AppButtonTone.danger),
        onPressed: null,
        child: const Text('Delete'),
      ),
    );
    expect(
      surface(tester, FilledButton).color,
      AppPalette.danger.withValues(alpha: 0.5),
    );
  });

  testWidgets('withAppComponents styles a theme of its own', (tester) async {
    final own = ThemeData(colorScheme: const ColorScheme.light());
    await pump(
      tester,
      emphases['OutlinedButton']!(() {}),
      theme: withAppComponents(own),
    );
    expect(drawn(tester, OutlinedButton).height, AppButtonSize.height);
  });

  group('focus ring', () {
    const ring = BorderSide(color: AppPalette.accent, width: 2, strokeAlign: 2);

    void drive(FocusHighlightStrategy strategy) {
      FocusManager.instance.highlightStrategy = strategy;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
    }

    BorderSide sideOf(WidgetTester tester, Type type) =>
        (surface(tester, type).shape! as OutlinedBorder).side;

    final focused = <Type, Widget Function({required bool focus})>{
      FilledButton: ({required focus}) => FilledButton(
        autofocus: focus,
        onPressed: () {},
        child: const Text('Save'),
      ),
      OutlinedButton: ({required focus}) => OutlinedButton(
        autofocus: focus,
        onPressed: () {},
        child: const Text('Save'),
      ),
      TextButton: ({required focus}) => TextButton(
        autofocus: focus,
        onPressed: () {},
        child: const Text('Save'),
      ),
      IconButton: ({required focus}) => IconButton(
        autofocus: focus,
        onPressed: () {},
        icon: const Icon(Icons.add),
      ),
      FloatingActionButton: ({required focus}) => FloatingActionButton(
        autofocus: focus,
        onPressed: () {},
        child: const Icon(Icons.add),
      ),
    };

    for (final MapEntry(key: type, value: build) in focused.entries) {
      testWidgets('$type: a ring for the keyboard only', (tester) async {
        drive(FocusHighlightStrategy.alwaysTraditional);
        await pump(tester, build(focus: false));
        final resting = sideOf(tester, type);
        expect(resting, isNot(ring));

        await pump(tester, const SizedBox());
        await pump(tester, build(focus: true));
        await tester.pumpAndSettle();
        expect(sideOf(tester, type), ring);

        await pump(tester, const SizedBox());
        drive(FocusHighlightStrategy.alwaysTouch);
        await pump(tester, build(focus: true));
        await tester.pumpAndSettle();
        expect(sideOf(tester, type), resting);
      });
    }

    testWidgets('an outlined button keeps its line until focused', (
      tester,
    ) async {
      drive(FocusHighlightStrategy.alwaysTraditional);
      await pump(tester, focused[OutlinedButton]!(focus: false));
      expect(
        sideOf(tester, OutlinedButton),
        BorderSide(color: buildDarkTheme().colorScheme.outline),
      );
    });

    testWidgets('every tone of AppButton keeps the ring', (tester) async {
      drive(FocusHighlightStrategy.alwaysTraditional);
      for (final style in [
        AppButton.filled(AppButtonTone.danger),
        AppButton.tinted(AppButtonTone.onImage),
      ]) {
        await pump(tester, const SizedBox());
        await pump(
          tester,
          FilledButton(
            autofocus: true,
            style: style,
            onPressed: () {},
            child: const Text('Save'),
          ),
        );
        await tester.pumpAndSettle();
        expect(sideOf(tester, FilledButton), ring);
      }
    });

    final painted = <Type, Widget Function({required bool focus})>{
      FilterChip: ({required focus}) => FilterChip(
        autofocus: focus,
        label: const Text('Tag'),
        onSelected: (_) {},
      ),
      Checkbox: ({required focus}) =>
          Checkbox(autofocus: focus, value: false, onChanged: (_) {}),
      AppCard: ({required focus}) =>
          AppCard(onTap: () {}, child: const Text('Open')),
    };

    for (final MapEntry(key: type, value: build) in painted.entries) {
      testWidgets('$type: a ring for the keyboard only', (tester) async {
        final drawsRing = paints..drrect(color: AppPalette.accent);
        Future<void> focusIt(FocusHighlightStrategy strategy) async {
          drive(strategy);
          await pump(tester, const SizedBox());
          await pump(tester, build(focus: false));
          expect(find.byType(type), isNot(drawsRing));
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
        }

        await focusIt(FocusHighlightStrategy.alwaysTraditional);
        expect(find.byType(type), drawsRing);
        await focusIt(FocusHighlightStrategy.alwaysTouch);
        expect(find.byType(type), isNot(drawsRing));
      });
    }
  });
}
