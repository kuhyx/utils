import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const on = {WidgetState.selected};
  const off = <WidgetState>{};
  const onButDisabled = {WidgetState.selected, WidgetState.disabled};

  for (final theme in [buildDarkTheme(), buildLightTheme()]) {
    final scheme = theme.colorScheme;
    group(scheme.brightness.name, () {
      test('everything that is on is an accent fill with ink on it', () {
        final fills = [
          theme.switchTheme.trackColor,
          theme.checkboxTheme.fillColor,
          theme.radioTheme.fillColor,
          theme.chipTheme.color,
          theme.segmentedButtonTheme.style!.backgroundColor,
        ];
        for (final fill in fills) {
          expect(fill!.resolve(on), AppPalette.accent);
          expect(fill.resolve(off), isNot(AppPalette.accent));
          expect(
            fill.resolve(onButDisabled),
            AppPalette.accent.withValues(alpha: 0.5),
          );
        }
        final marks = [
          theme.switchTheme.thumbColor!.resolve(on),
          theme.checkboxTheme.checkColor!.resolve(on),
          theme.segmentedButtonTheme.style!.foregroundColor!.resolve(on),
          theme.navigationBarTheme.iconTheme!.resolve(on)!.color,
          theme.navigationDrawerTheme.iconTheme!.resolve(on)!.color,
          theme.navigationDrawerTheme.labelTextStyle!.resolve(on)!.color,
          theme.navigationRailTheme.selectedIconTheme!.color,
          theme.listTileTheme.selectedColor,
          scheme.onSecondaryContainer,
        ];
        expect(marks, everyElement(AppPalette.onFill));
        expect(theme.listTileTheme.selectedTileColor, AppPalette.accent);
        expect(theme.navigationBarTheme.indicatorColor, AppPalette.accent);
        expect(theme.navigationRailTheme.indicatorColor, AppPalette.accent);
      });

      test('what is not on keeps the text colours', () {
        final bar = theme.navigationBarTheme;
        expect(bar.iconTheme!.resolve(off)!.color, scheme.onSurfaceVariant);
        expect(
          bar.labelTextStyle!.resolve(off)!.color,
          scheme.onSurfaceVariant,
        );
        expect(bar.labelTextStyle!.resolve(on)!.color, scheme.onSurface);
        final drawer = theme.navigationDrawerTheme;
        expect(drawer.iconTheme!.resolve(off)!.color, scheme.onSurfaceVariant);
        expect(drawer.labelTextStyle!.resolve(off)!.color, scheme.onSurface);
      });

      test("every text style names the page's font", () {
        final styles = [
          theme.appBarTheme.titleTextStyle,
          theme.navigationBarTheme.labelTextStyle!.resolve(on),
          theme.navigationDrawerTheme.labelTextStyle!.resolve(off),
          theme.filledButtonTheme.style!.textStyle!.resolve(off),
          theme.outlinedButtonTheme.style!.textStyle!.resolve(off),
          theme.textButtonTheme.style!.textStyle!.resolve(off),
          theme.segmentedButtonTheme.style!.textStyle!.resolve(off),
          theme.floatingActionButtonTheme.extendedTextStyle,
          theme.listTileTheme.titleTextStyle,
          theme.listTileTheme.subtitleTextStyle,
          theme.dialogTheme.titleTextStyle,
          theme.dialogTheme.contentTextStyle,
          theme.chipTheme.labelStyle,
          theme.tooltipTheme.textStyle,
          theme.dataTableTheme.headingTextStyle,
        ].nonNulls;
        expect(styles, hasLength(greaterThan(10)));
        for (final style in styles) {
          expect(style.fontFamily, theme.textTheme.bodyMedium!.fontFamily);
        }
      });

      test('nothing has a shadow', () {
        expect([
          theme.appBarTheme.elevation,
          theme.appBarTheme.scrolledUnderElevation,
          theme.bottomSheetTheme.elevation,
          theme.cardTheme.elevation,
          theme.chipTheme.elevation,
          theme.dialogTheme.elevation,
          theme.drawerTheme.elevation,
          theme.navigationBarTheme.elevation,
          theme.popupMenuTheme.elevation,
          theme.snackBarTheme.elevation,
        ], everyElement(0));
      });

      testWidgets('a picked chip is gold with an ink label', (tester) async {
        for (final selected in [true, false]) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(selected),
              theme: theme,
              home: Scaffold(
                body: ChoiceChip(
                  label: const Text('Week'),
                  selected: selected,
                  onSelected: (_) {},
                ),
              ),
            ),
          );
          final label = tester.widget<RichText>(
            find.descendant(
              of: find.text('Week'),
              matching: find.byType(RichText),
            ),
          );
          expect(
            label.text.style?.color,
            selected ? AppPalette.onFill : scheme.onSurface,
          );
          expect(
            theme.chipTheme.side,
            isA<WidgetStateBorderSide>().having(
              (side) => side.resolve(selected ? on : off)?.color,
              'line',
              selected ? AppPalette.accent : scheme.outline,
            ),
          );
        }
      });

      testWidgets('a picked row has ink in both its lines', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: ListTile(
                selected: true,
                title: Text('Inbox'),
                subtitle: Text('3 new'),
              ),
            ),
          ),
        );
        for (final words in ['Inbox', '3 new']) {
          final line = tester.widget<RichText>(
            find.descendant(
              of: find.text(words),
              matching: find.byType(RichText),
            ),
          );
          expect(line.text.style?.color, AppPalette.onFill, reason: words);
        }
      });

      for (final tone in AppPillTone.values) {
        testWidgets('a ${tone.name} pill reads in the text colour', (
          tester,
        ) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: AppPill('Due', tone: tone, icon: Icons.schedule),
              ),
            ),
          );
          expect(
            tester.widget<Text>(find.text('Due')).style?.color,
            scheme.onSurface,
          );
          expect(
            tester.widget<Icon>(find.byType(Icon)).color,
            tone.color ?? scheme.onSurfaceVariant,
          );
        });
      }
    });
  }

  Future<void> pumpCard(WidgetTester tester, AppCard card) => tester.pumpWidget(
    MaterialApp(
      theme: buildDarkTheme(),
      home: Scaffold(body: card),
    ),
  );

  testWidgets('a card without a tap is not a button', (tester) async {
    await pumpCard(tester, const AppCard(child: Text('Facts')));
    expect(find.byType(InkWell), findsNothing);
    final material = tester.widget<Material>(
      find.descendant(of: find.byType(Card), matching: find.byType(Material)),
    );
    expect(material.color, AppPalette.inkRaised1);
  });

  testWidgets('a card with a tap is one button', (tester) async {
    var taps = 0;
    await pumpCard(
      tester,
      AppCard(onTap: () => taps++, selected: true, child: const Text('Open')),
    );
    await tester.tap(find.text('Open'));
    expect(taps, 1);
    expect(
      tester.getSemantics(find.text('Open')),
      isSemantics(isButton: true, isSelected: true, label: 'Open'),
    );
    final shape = tester.widget<Card>(find.byType(Card)).shape;
    expect(
      shape,
      isA<RoundedRectangleBorder>().having(
        (shape) => shape.side.color,
        'line',
        AppPalette.accent,
      ),
    );
  });
}
