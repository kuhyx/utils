import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget body) => MaterialApp(
  theme: buildLightTheme(),
  darkTheme: buildDarkTheme(),
  home: Scaffold(body: Center(child: body)),
);

void main() {
  Future<void> fails(WidgetTester tester, Widget body, String why) async {
    await tester.pumpWidget(_app(body));
    await expectLater(
      () => expectWcagAaa(tester),
      throwsA(
        isA<TestFailure>().having(
          (e) => '${e.message}',
          'message',
          contains(why),
        ),
      ),
    );
  }

  testWidgets('a page of shared parts holds AAA', (tester) async {
    await tester.pumpWidget(
      _app(
        ListView(
          children: [
            const AppPill('Late', tone: AppPillTone.danger, icon: Icons.error),
            for (final tone in AppPillTone.values) ...[
              AppDayCell('7', tone: tone, icon: Icons.check, onTap: () {}),
              AppDayCell('8', tone: tone, muted: true, onTap: () {}),
              AppDayCell('9', tone: tone, selected: true, onTap: () {}),
            ],
            const TextField(decoration: InputDecoration(labelText: 'Name')),
            FilledButton(onPressed: () {}, child: const Text('Save')),
            const FilledButton(onPressed: null, child: Text('Off')),
          ],
        ),
      ),
    );
    await expectWcagAaa(tester);
  });

  testWidgets('faint text fails, an exempt one does not', (tester) async {
    const grey = Color(0xFF808080);
    const text = Text('Faint', style: TextStyle(color: grey));
    await fails(tester, text, '"Faint" is');
    await expectWcagAaa(tester, except: {find.text('Faint'): 'a logo'});
    await fails(
      tester,
      const Opacity(opacity: 0.4, child: Text('Thin')),
      '"Thin" is',
    );
    await fails(
      tester,
      const Icon(Icons.add, color: Color(0xFF5F5F5F)),
      'icon U+',
    );
  });

  testWidgets('a line of text is not the background of the next', (
    tester,
  ) async {
    const style = TextStyle(fontSize: 16, height: 1);
    await tester.pumpWidget(
      _app(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('a wide first line', style: style),
            Text('next', style: style),
            Text('a wide third line', style: style),
          ],
        ),
      ),
    );
    await expectWcagAaa(tester);
  });

  testWidgets('a small target, a nameless one and a mouse-only one fail', (
    tester,
  ) async {
    await fails(
      tester,
      InkWell(onTap: () {}, child: const Text('Go')),
      'tap target size',
    );
    await fails(
      tester,
      InkWell(onTap: () {}, child: const SizedBox.square(dimension: 60)),
      'semantic label',
    );
    await fails(
      tester,
      GestureDetector(
        onTap: () {},
        child: const SizedBox(height: 60, child: Text('Mouse')),
      ),
      'keyboard cannot reach it',
    );
  });

  testWidgets('content cut off in a narrow window or at 200% fails', (
    tester,
  ) async {
    await fails(
      tester,
      const Row(children: [SizedBox(width: 500, height: 9)]),
      'a window 320 px wide',
    );
    await expectWcagAaa(tester, reflow: false);
    await fails(
      tester,
      const SizedBox(height: 30, child: Column(children: [Text('Tall')])),
      'text at 200%',
    );
  });

  testWidgets('the page under a dialog is not measured', (tester) async {
    await tester.pumpWidget(_app(const Text('Under')));
    await tester.pump();
    final context = tester.element(find.text('Under'));
    final shown = showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Sure?'),
        actions: [TextButton(onPressed: () {}, child: const Text('Yes'))],
      ),
    );
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await shown;
  });

  testWidgets('a sheet with a handle holds AAA, as Escape closes it', (
    tester,
  ) async {
    Future<void> open({required bool closes}) async {
      await tester.pumpWidget(_app(const Text('Page')));
      showModalBottomSheet<void>(
        context: tester.element(find.text('Page')),
        isDismissible: closes,
        builder: (_) => const Text('Sheet'),
      ).ignore();
      await tester.pumpAndSettle();
    }

    await open(closes: true);
    await expectWcagAaa(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Sheet'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await open(closes: false);
    await expectLater(() => expectWcagAaa(tester), throwsA(isA<TestFailure>()));
  });
}
