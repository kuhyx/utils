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
    testWidgets('a menu field is as high as a text field on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      for (final decoration in const [
        InputDecoration(),
        InputDecoration(labelText: 'Number'),
        InputDecoration(prefixIcon: Icon(Icons.flag)),
      ]) {
        await _pump(
          tester,
          buildDarkTheme(),
          AppMenuField(
            initialValue: 1,
            items: _items,
            onChanged: (_) {},
            decoration: decoration,
          ),
        );
        expect(tester.getSize(find.byType(AppMenuField<int>)).height, 48);
        expect(_sizeOf(tester, 'One'), AppTextSize.body);
      }
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('a DropdownMenu is as high as a text field on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      await _pump(
        tester,
        buildDarkTheme(),
        const DropdownMenu(
          initialSelection: 1,
          dropdownMenuEntries: [DropdownMenuEntry(value: 1, label: 'One')],
        ),
      );
      expect(tester.getSize(find.byType(DropdownMenu<int>)).height, 48);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('a pick is told and shown, in the same letters', (tester) async {
    int? picked;
    await _pump(
      tester,
      buildLightTheme(),
      AppMenuField(
        initialValue: 1,
        items: _items,
        onChanged: (v) => picked = v,
      ),
    );
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect(_sizeOf(tester, 'Two, the longest'), AppTextSize.body);
    await tester.tap(find.text('Two, the longest').last);
    await tester.pumpAndSettle();
    expect(picked, 2);
    expect(find.text('Two, the longest').hitTestable(), findsOneWidget);
  });

  testWidgets('beside other parts it is as wide as its longest choice', (
    tester,
  ) async {
    await _pump(
      tester,
      buildDarkTheme(),
      Row(
        children: [
          IntrinsicWidth(
            child: AppMenuField(
              initialValue: 1,
              items: _items,
              onChanged: (_) {},
            ),
          ),
          const Text('beside'),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    final size = tester.getSize(find.byType(AppMenuField<int>));
    expect(size.height, 48);
    expect(size.width, inInclusiveRange(120, 320));
  });
}
