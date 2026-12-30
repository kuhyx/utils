import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Color? _fillOf(WidgetTester tester, String words) => tester
    .widget<Material>(
      find
          .ancestor(of: find.text(words), matching: find.byType(Material))
          .first,
    )
    .color;

void main() {
  for (final (name, theme) in [
    ('dark', buildDarkTheme()),
    ('light', buildLightTheme()),
  ]) {
    final scheme = theme.colorScheme;

    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(body: child),
      ),
    );

    testWidgets('$name: a card shows on the page, a dialog and a card', (
      tester,
    ) async {
      await pump(
        tester,
        const Column(
          children: [
            AppCard(child: Text('page')),
            Dialog(child: AppCard(child: Text('dialog'))),
            AppCard(
              child: AppCard(child: AppCard(child: Text('third'))),
            ),
          ],
        ),
      );
      expect(_fillOf(tester, 'page'), scheme.surfaceContainer);
      expect(_fillOf(tester, 'dialog'), scheme.surface);
      expect(_fillOf(tester, 'third'), scheme.surfaceContainer);
      expect(scheme.surface, isNot(scheme.surfaceContainer));
    });

    testWidgets('$name: a hovered card is opaque and looks as before', (
      tester,
    ) async {
      await pump(tester, AppCard(onTap: () {}, child: const Text('page')));
      final hover = tester.widget<InkWell>(find.byType(InkWell)).hoverColor!;
      expect(hover.a, 1);
      expect(
        hover,
        Color.alphaBlend(theme.hoverColor, scheme.surfaceContainer),
      );
      expect(hover, isNot(scheme.surfaceContainer));
    });

    for (final tone in AppPillTone.values) {
      testWidgets('$name: a ${tone.name} banner looks like a pill, 56 high', (
        tester,
      ) async {
        await pump(
          tester,
          Column(
            children: [
              AppBanner('Offline', tone: tone, icon: Icons.cloud_off),
              AppPill('Due', tone: tone),
            ],
          ),
        );
        final looks = tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byWidgetPredicate(
                  (widget) => widget is AppBanner || widget is AppPill,
                ),
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((box) => box.decoration)
            .toSet();
        expect(looks, {tone.decoration(scheme)});
        expect(tester.getSize(find.byType(AppBanner)).height, 56);
        expect(
          tester.widget<Text>(find.text('Offline')).style?.color,
          scheme.onSurface,
        );
      });
    }
  }

  testWidgets('a banner shows its action', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: AppBanner(
            'Offline',
            action: TextButton(
              onPressed: () => taps++,
              child: const Text('Retry'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Retry'));
    expect(taps, 1);
  });

  testWidgets('an icon pill is even on both sides and has a name', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: const Scaffold(
          body: Center(child: AppPill.icon(Icons.check, label: 'Read')),
        ),
      ),
    );
    final pill = tester.getRect(find.byType(AppPill));
    final icon = tester.getRect(find.byType(Icon));
    expect(icon.left - pill.left, pill.right - icon.right);
    expect(find.byType(Text), findsNothing);
    expect(find.bySemanticsLabel('Read'), findsOneWidget);
  });
}
