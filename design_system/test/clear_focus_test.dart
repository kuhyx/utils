import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// Two buttons on top of each other, as a page with actions has them.
  const corner = Column(
    key: Key('corner'),
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      FloatingActionButton(onPressed: null, child: Icon(Icons.add)),
      SizedBox(width: 200, height: 56, child: Card()),
    ],
  );

  Future<void> open(WidgetTester tester, {bool reverse = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: ClearFocus.builder,
        home: Scaffold(
          floatingActionButton: corner,
          body: ListView(
            reverse: reverse,
            padding: const EdgeInsets.symmetric(vertical: 160),
            children: [
              for (var i = 0; i < 30; i++)
                ListTile(title: Text('$i'), onTap: () {}),
            ],
          ),
        ),
      ),
    );
  }

  /// The rows a key has landed on under the corner.
  Future<int> hidden(WidgetTester tester, LogicalKeyboardKey key) async {
    var count = 0;
    for (var i = 0; i < 40; i++) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      final under = tester.getRect(find.byKey(const Key('corner')));
      if (primaryFocus!.rect.overlaps(under)) count++;
    }
    return count;
  }

  testWidgets('a row the keyboard walks to stays clear', (tester) async {
    await open(tester);
    expect(await hidden(tester, LogicalKeyboardKey.tab), 0);
  });

  testWidgets('also in a list that grows upwards', (tester) async {
    await open(tester, reverse: true);
    // Away from the newest rows, as when a conversation is read further up.
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(await hidden(tester, LogicalKeyboardKey.tab), 0);
  });

  testWidgets('a finger leaves the list where it is', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await open(tester);
    expect(await hidden(tester, LogicalKeyboardKey.tab), isPositive);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a row stays clear of a header that floats over the list', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: ClearFocus.builder,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              const SliverFloatingHeader(child: Material(child: TextField())),
              SliverList.list(
                children: [
                  for (var i = 0; i < 60; i++)
                    ListTile(title: Text('$i'), onTap: () {}),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    Future<int> hidden(int times) async {
      var count = 0;
      for (var i = 0; i < times; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final header = find.byType(TextField);
        if (header.evaluate().isEmpty ||
            primaryFocus!.context!
                    .findAncestorWidgetOfExactType<SliverFloatingHeader>() !=
                null) {
          continue;
        }
        if (primaryFocus!.rect.overlaps(tester.getRect(header))) count++;
      }
      return count;
    }

    expect(await hidden(40), 0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(await hidden(4), 0);
    // With Shift held a wheel turns sideways.
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    // A wheel brings the header back over the rows.
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(400, 300),
        scrollDelta: Offset(0, -87),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(await hidden(14), 0);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });

  for (final reverse in [false, true]) {
    for (final back in [false, true]) {
      for (final lazy in [false, true]) {
        testWidgets('each control is in sight, also round the end '
            '(reverse: $reverse, back: $back, lazy: $lazy)', (tester) async {
          final rows = [
            for (var i = 0; i < 40; i++)
              ListTile(title: Text('$i'), onTap: () {}),
          ];
          await tester.pumpWidget(
            MaterialApp(
              // An app may have it round its pages too.
              builder: ClearFocus.builder,
              home: AppPage(
                name: 'Rows',
                actions: [
                  IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
                ],
                body: lazy
                    ? ListView(reverse: reverse, children: rows)
                    : SingleChildScrollView(
                        reverse: reverse,
                        child: Column(children: rows),
                      ),
              ),
            ),
          );
          if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          final hidden = <String>[];
          for (var i = 0; i < 95; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
            final at = primaryFocus!.rect;
            if (at.top < -0.5 || at.bottom > 600.5) hidden.add('$i: $at');
          }
          if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          expect(hidden, isEmpty);
        });
      }
    }
  }
}
