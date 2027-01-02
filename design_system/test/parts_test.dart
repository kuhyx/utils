import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget page(Widget child) => MaterialApp(
  theme: buildDarkTheme(),
  home: Scaffold(body: Center(child: child)),
);

BoxDecoration boxOf(WidgetTester tester, Type part) => tester
    .widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(part),
        matching: find.byType(DecoratedBox),
      ),
    )
    .map((box) => box.decoration)
    .whereType<BoxDecoration>()
    .first;

void main() {
  testWidgets('a tap area is a named button without a look', (tester) async {
    var taps = 0;
    var holds = 0;
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      page(
        AppTap(
          label: 'Open the cover',
          onTap: () => taps++,
          onLongPress: () => holds++,
          child: const SizedBox.square(dimension: 60),
        ),
      ),
    );
    await tester.tap(find.byType(AppTap));
    await tester.longPress(find.byType(AppTap));
    expect((taps, holds), (1, 1));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Open the cover')),
      isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('a hold alone leaves the tap to the page around it', (
    tester,
  ) async {
    var turns = 0;
    var holds = 0;
    await tester.pumpWidget(
      page(
        GestureDetector(
          onTap: () => turns++,
          child: AppTap(
            label: 'Page 3',
            onTap: null,
            onLongPress: () => holds++,
            child: const ColoredBox(
              color: AppPalette.accent,
              child: SizedBox.square(dimension: 60),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(AppTap));
    await tester.longPress(find.byType(AppTap));
    expect((turns, holds), (1, 1));
    expect(find.bySemanticsLabel('Page 3'), findsOneWidget);
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('a cell with no text is a tile with a line', (tester) async {
    await tester.pumpWidget(
      page(const AppDayCell('', label: 'Tile 1', onTap: null)),
    );
    expect(boxOf(tester, AppDayCell).border, isNotNull);
    await tester.pumpWidget(page(const AppDayCell('1', onTap: null)));
    expect(boxOf(tester, AppDayCell).border, isNull);
  });

  testWidgets('a picture takes a tap only when it has one', (tester) async {
    await tester.pumpWidget(page(const AppPhoto(child: SizedBox(width: 9))));
    expect(find.byType(AppTap), findsNothing);
    await tester.pumpWidget(
      page(
        AppPhoto(selected: true, onTap: () {}, child: const SizedBox(width: 9)),
      ),
    );
    expect(find.byType(AppTap), findsOneWidget);
    expect(boxOf(tester, AppPhoto).border, isNotNull);
  });

  testWidgets('a photo opens over the screen, zooms and closes', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(
        Builder(
          builder: (context) => AppPhoto(
            label: 'Zoom',
            onTap: () => showPhoto(
              context,
              title: 'Receipt',
              child: const SizedBox(width: 40, height: 30),
            ),
            child: const SizedBox.square(dimension: 50),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(AppPhoto));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Receipt'), findsOneWidget);
    final zoom = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    for (final scale in [3.0, 1.0]) {
      await tester.tap(find.byType(InteractiveViewer));
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.byType(InteractiveViewer));
      await tester.pumpAndSettle();
      expect(zoom.value.getMaxScaleOnAxis(), scale);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AppPhotoViewer), findsNothing);
  });

  testWidgets('the second floating button is quiet, and one fades when off', (
    tester,
  ) async {
    Color? fill() => tester
        .widget<FloatingActionButton>(find.byType(FloatingActionButton))
        .backgroundColor;
    for (final (quiet, action, color) in [
      (false, () {}, AppPalette.accent),
      (true, () {}, buildDarkTheme().colorScheme.surfaceContainerHighest),
      (false, null, AppPalette.accent.withValues(alpha: 0.5)),
    ]) {
      await tester.pumpWidget(
        page(
          AppButton.floating(
            icon: Icons.mic,
            label: 'Go',
            quiet: quiet,
            onPressed: action,
          ),
        ),
      );
      expect(fill(), color);
    }
  });

  testWidgets('a picked day is an accent fill, today has the line', (
    tester,
  ) async {
    var picked = 0;
    Future<BoxDecoration> cell({
      bool selected = false,
      bool today = false,
      VoidCallback? onTap,
    }) async {
      await tester.pumpWidget(
        page(
          AppDayCell(
            '7',
            label: '7 May, met',
            tone: AppPillTone.success,
            icon: Icons.check,
            selected: selected,
            today: today,
            below: const Text('2 h'),
            onTap: onTap,
          ),
        ),
      );
      return boxOf(tester, AppDayCell);
    }

    expect((await cell(selected: true)).color, AppPalette.accent);
    final now = await cell(today: true, onTap: () => picked++);
    expect(now.border, isNotNull);
    expect(now.color, AppPalette.success.withValues(alpha: 0.24));
    await tester.tap(find.text('7'));
    expect(picked, 1);
    expect(tester.getSize(find.byType(AppDayCell)).height, greaterThan(47));
  });

  testWidgets('a key of a pad is a floating button that fills its cell', (
    tester,
  ) async {
    final typed = <String>[];
    for (final quiet in [true, false]) {
      await tester.pumpWidget(
        page(
          SizedBox(
            width: 90,
            height: 70,
            child: AppButton.floating(
              label: 'Five',
              quiet: quiet,
              onPressed: () => typed.add('5'),
              onLongPress: () => typed.add('+'),
              sign: const Text('5'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('5'));
      await tester.longPress(find.text('5'));
      final button = find.byType(FloatingActionButton);
      expect(tester.getSize(button), const Size(86, 66));
      expect(find.byType(Tooltip), findsNothing);
      expect(find.byType(Hero), findsNothing);
      expect(
        tester.getSemantics(find.text('5')),
        isSemantics(label: 'Five', isButton: true, hasLongPressAction: true),
      );
      final scheme = Theme.of(tester.element(button)).colorScheme;
      expect(
        tester.widget<FloatingActionButton>(button).backgroundColor,
        quiet ? scheme.surfaceContainerHighest : scheme.primary,
      );
      final digit = tester.widget<RichText>(find.byType(RichText)).text.style;
      expect(digit?.fontSize, AppTextSize.title);
      expect(digit?.fontFamily, isNotNull);
    }
    expect(typed, ['5', '+', '5', '+']);
  });

  testWidgets('the fill of a bubble says who wrote it', (tester) async {
    var menus = 0;
    for (final (mine, fill) in [
      (true, AppPalette.accent),
      (false, AppPalette.inkRaised2),
    ]) {
      await tester.pumpWidget(
        page(
          AppBubble(
            mine: mine,
            selected: true,
            onLongPress: () => menus++,
            child: const Text('Hi'),
          ),
        ),
      );
      final bubble = find.descendant(
        of: find.byType(AppBubble),
        matching: find.byType(Material),
      );
      expect(tester.widget<Material>(bubble).color, fill);
      await tester.longPress(find.text('Hi'));
    }
    expect(menus, 2);
  });

  testWidgets('a pin takes the ink that reads best on its colour', (
    tester,
  ) async {
    Future<Color?> inkOn(int fill) async {
      await tester.pumpWidget(
        page(AppPin(color: Color(fill), child: const Icon(Icons.home))),
      );
      return IconTheme.of(tester.element(find.byIcon(Icons.home))).color;
    }

    expect(await inkOn(0xFF102030), AppPalette.textOnDark);
    // A light ink would be 2.97:1 here, under the 3:1 of a sign.
    expect(await inkOn(0xFF4285F4), AppPalette.onFill);
  });

  testWidgets('dots, pins and surfaces draw their one look', (tester) async {
    await tester.pumpWidget(
      page(
        const Column(
          children: [
            AppDot(hollow: true, label: 'Weekend'),
            AppPageDots(count: 3, current: 1, upTo: true),
            AppPin(color: Color(0xFF102030), child: Text('7')),
            AppPin(child: Icon(Icons.home)),
            AppPanel(child: Text('panel')),
            AppWell(child: Text('well')),
            AppWell.code('select 1'),
            AppQuote(tone: AppPillTone.info, child: Text('quote')),
            AppPill('L4', color: Color(0xFF00AA00), icon: Icons.tram),
          ],
        ),
      ),
    );
    expect(boxOf(tester, AppDot).color, isNull);
    final on = tester
        .widgetList<AppDot>(
          find.descendant(
            of: find.byType(AppPageDots),
            matching: find.byType(AppDot),
          ),
        )
        .where((dot) => dot.color == AppPalette.accent);
    expect(on, hasLength(2));
    expect(
      boxOf(tester, AppPill).color,
      const Color(0xFF00AA00).withValues(alpha: 0.16),
    );
    expect(find.text('select 1'), findsOneWidget);
    expect(
      DefaultTextStyle.of(tester.element(find.text('7'))).style.color,
      AppPalette.textOnDark,
    );
  });
}
