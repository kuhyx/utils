import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _page(Widget child, {bool still = true}) => MaterialApp(
  theme: buildDarkTheme(),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  testWidgets('a pointer opens the word and its drawing', (tester) async {
    await tester.pumpWidget(
      _page(
        AppTip(
          word: 'Copy',
          demo: AppDemo.copy,
          child: IconButton(onPressed: () {}, icon: const Icon(Icons.copy)),
        ),
      ),
    );
    expect(find.byTooltip('Copy'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(IconButton)));
    await tester.pump(AppTip.hoverAfter);
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    expect(find.byType(AppDemoView), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsNothing);
  });

  testWidgets('the word is the name of the control', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _page(
        AppTip(
          word: 'Copy',
          child: IconButton(onPressed: () {}, icon: const Icon(Icons.copy)),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(IconButton)),
      isSemantics(tooltip: 'Copy', isButton: true, hasTapAction: true),
    );
    await expectWcagAaa(tester);
    semantics.dispose();
  });

  testWidgets('a long press opens it and does not act', (tester) async {
    var acted = 0;
    await tester.pumpWidget(
      _page(
        AppTip(
          word: 'Undo',
          above: true,
          child: IconButton(
            onPressed: () => acted++,
            icon: const Icon(Icons.undo),
          ),
        ),
      ),
    );
    await tester.longPress(find.byType(IconButton));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Undo'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text('Undo')).dy,
      lessThan(tester.getTopLeft(find.byType(IconButton)).dy),
    );
    expect(acted, 0);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('the keyboard opens it and closes it', (tester) async {
    FocusManager.instance.highlightStrategy = .alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = .automatic);
    Widget button(String word) => AppTip(
      word: word,
      child: TextButton(onPressed: () {}, child: const Icon(Icons.add)),
    );
    await tester.pumpWidget(
      _page(Row(children: [button('Add'), button('Send')])),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(find.text('Add'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(find.text('Add'), findsNothing);
    expect(find.text('Send'), findsOneWidget);
  });

  testWidgets('each drawing runs through', (tester) async {
    for (final demo in AppDemo.values) {
      await tester.pumpWidget(_page(AppDemoView(demo), still: false));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 240));
      }
      expect(tester.takeException(), isNull, reason: demo.name);
      expect(tester.getSize(find.byType(AppDemoView)).width, 144);
    }
  });

  testWidgets('a drawing comes to rest where each frame is dear', (
    tester,
  ) async {
    AppDemoView.rounds = 3;
    addTearDown(() => AppDemoView.rounds = null);
    await tester.pumpWidget(
      _page(const AppDemoView(AppDemo.add), still: false),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
