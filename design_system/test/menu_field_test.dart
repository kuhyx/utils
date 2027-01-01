import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _items = [
  DropdownMenuItem(value: 1, child: Text('One')),
  DropdownMenuItem(value: 2, child: Text('Two, the longest')),
];

Future<void> _pump(WidgetTester tester, ThemeData theme, Widget child) =>
    tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(body: Center(child: child)),
      ),
    );

double _sizeOf(WidgetTester tester, String text) => tester
    .renderObject<RenderParagraph>(find.text(text).last)
    .text
    .style!
    .fontSize!;

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
    testWidgets('a menu field is as high as a button on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      await _pump(
        tester,
        buildDarkTheme(),
        Row(
          children: [
            AppMenuField(
              initialValue: 1,
              items: _items,
              tooltip: 'Number',
              onChanged: (_) {},
            ),
            OutlinedButton(onPressed: () {}, child: const Text('Beside')),
          ],
        ),
      );
      expect(
        tester.getSize(find.byType(AppMenuField<int>)).height,
        tester.getSize(find.widgetWithText(OutlinedButton, 'Beside')).height,
      );
      expect(_sizeOf(tester, 'One'), AppTextSize.label);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('in a form its name is above it, and said once', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      buildDarkTheme(),
      AppMenuField(
        initialValue: 1,
        items: _items,
        tooltip: 'Number',
        showsLabel: true,
        onChanged: (_) {},
      ),
    );
    expect(
      tester.getBottomLeft(find.text('Number')).dy,
      lessThan(tester.getTopLeft(find.byType(OutlinedButton)).dy),
    );
    expect(find.bySemanticsLabel('Number'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a pick is told, and the menu has the letters of a list', (
    tester,
  ) async {
    int? picked;
    await _pump(
      tester,
      buildLightTheme(),
      AppMenuField(
        initialValue: 1,
        items: _items,
        tooltip: 'Number',
        onChanged: (v) => picked = v,
      ),
    );
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect(_sizeOf(tester, 'Two, the longest'), AppTextSize.body);
    await tester.tap(find.text('Two, the longest').last);
    await tester.pumpAndSettle();
    expect(picked, 2);
  });

  testWidgets('a field is a button that shows the pick and changes it', (
    tester,
  ) async {
    final picked = <int?>[];
    await _pump(
      tester,
      buildDarkTheme(),
      AppMenuField(
        initialValue: 1,
        items: _items,
        tooltip: 'Number',
        icon: const Icon(Icons.flag),
        onChanged: picked.add,
      ),
    );
    final face = find.byType(OutlinedButton);
    expect(tester.getSize(face).height, 48);
    expect(find.byTooltip('Number'), findsOneWidget);
    expect(find.byIcon(Icons.flag), findsOneWidget);
    await tester.tap(face);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tap(find.text('Two, the longest'));
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    // The same pick again is told too: it may open something ("Custom").
    await tester.tap(face);
    await tester.pumpAndSettle();
    await tester.tap(find.text('One').last);
    await tester.pumpAndSettle();
    expect(picked, [2, 1]);
  });

  testWidgets('a field cuts a long choice, and is gold when on', (
    tester,
  ) async {
    await _pump(
      tester,
      buildDarkTheme(),
      SizedBox(
        width: 120,
        child: AppMenuField(
          initialValue: 2,
          items: _items,
          tooltip: 'Number',
          on: true,
          onChanged: (_) {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(FilledButton), findsOneWidget);
  });

  testWidgets('a long menu opens at the choice shown', (tester) async {
    await _pump(
      tester,
      buildDarkTheme(),
      AppMenuField(
        initialValue: 70,
        items: [
          for (var i = 0; i < 95; i++)
            DropdownMenuItem(value: i, child: Text('$i')),
        ],
        tooltip: 'Number',
        onChanged: (_) {},
      ),
    );
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check).hitTestable(), findsOneWidget);
  });

  for (final (name, view, field) in const [
    ('upright', Size(384, 853), Alignment.topCenter),
    ('sideways', Size(853, 384), Alignment.center),
  ]) {
    testWidgets('a long menu stays between the bars of a phone held $name', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = view
        ..padding = const FakeViewPadding(top: 47, bottom: 34)
        ..viewPadding = const FakeViewPadding(top: 47, bottom: 34);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDarkTheme(),
          home: Scaffold(
            // It takes the padding off for what is in it.
            body: SafeArea(
              child: Align(
                alignment: field,
                child: AppMenuField(
                  initialValue: 3,
                  items: [
                    for (var i = 0; i < 40; i++)
                      DropdownMenuItem(value: i, child: Text('Choice $i')),
                  ],
                  tooltip: 'Number',
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();
      final menu = tester.getRect(
        find.ancestor(
          of: find.byType(MenuItemButton).first,
          matching: find.byType(SingleChildScrollView),
        ),
      );
      expect(menu.top, greaterThanOrEqualTo(47));
      expect(menu.bottom, lessThanOrEqualTo(view.height - 34));
      // The last choice can be reached.
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -9000),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('Choice 39')).bottom,
        lessThanOrEqualTo(view.height - 34),
      );
    });
  }

  testWidgets('a long menu stays above an open keyboard', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(384, 853)
      ..padding = const FakeViewPadding(top: 47)
      ..viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    await _pump(
      tester,
      buildDarkTheme(),
      AppMenuField(
        items: [
          for (var i = 0; i < 40; i++)
            DropdownMenuItem(value: i, child: Text('$i')),
        ],
        tooltip: 'Number',
        onChanged: (_) {},
      ),
    );
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    final menu = tester.getRect(find.byType(SingleChildScrollView));
    expect(menu.top, greaterThanOrEqualTo(47));
    expect(menu.bottom, lessThanOrEqualTo(553));
  });

  testWidgets('a field without onChanged is off', (tester) async {
    await _pump(
      tester,
      buildDarkTheme(),
      const AppMenuField<int>(
        initialValue: 1,
        items: _items,
        tooltip: '',
        onChanged: null,
      ),
    );
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
  });
}
