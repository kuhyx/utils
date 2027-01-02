import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_recorder/app_recorder.dart';
import 'package:app_recorder/src/recorder.dart';
import 'package:app_recorder/src/scene.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  fresh();

  testWidgets('a tap has its button, its page and its place', (t) async {
    allow();
    await start(
      t,
      page(
        Column(
          children: [
            TextButton(onPressed: () {}, child: const Text('Add')),
            IconButton(
              onPressed: () {},
              tooltip: 'Share',
              icon: const Icon(Icons.share),
            ),
            const TextButton(onPressed: null, child: Text('Off')),
          ],
        ),
      ),
    );
    await t.tap(find.text('Add'));
    await t.tap(find.byIcon(Icons.share));
    final held = await t.startGesture(t.getCenter(find.text('Add')));
    await held.up(timeStamp: kLongPressTimeout);
    await t.tap(find.text('Off'), warnIfMissed: false);
    final ui = lines('ui');
    expect(ui.map((l) => l['label']), ['Add', 'Share', 'Add', 'Off']);
    expect(ui.map((l) => l['what']), ['tapped', 'tapped', 'held', 'tapped']);
    expect(ui.map((l) => l['dead'] ?? false), [false, false, false, true]);
    expect(ui.first, containsPair('page', 'Shopping'));
    expect(ui.first, containsPair('app', 'com.kuhy.test'));
    expect([ui.first['w'], ui.first['h']], [800, 600]);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a picture, a link, a slider and a barrier have names', (
    t,
  ) async {
    allow();
    final link = TapGestureRecognizer()..onTap = () {};
    addTearDown(link.dispose);
    late BuildContext context;
    await start(
      t,
      page(
        Builder(
          builder: (c) {
            context = c;
            return Column(
              children: [
                GestureDetector(
                  onTap: () {},
                  child: const SizedBox(
                    key: Key('bare'),
                    width: 50,
                    height: 50,
                    child: ColoredBox(color: Colors.red),
                  ),
                ),
                Text.rich(TextSpan(text: 'Terms', recognizer: link)),
                Slider(value: 0.5, label: 'Loud', onChanged: (_) {}),
              ],
            );
          },
        ),
      ),
    );
    await t.tap(find.byKey(const Key('bare')));
    await t.tap(find.text('Terms', findRichText: true));
    await t.tap(find.byType(Slider));
    showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(title: Text('Delete the list?')),
    ).ignore();
    await t.pumpAndSettle();
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    final ui = lines('ui');
    expect(ui.map((l) => l['dead']), everyElement(isNull));
    expect(ui.map((l) => l['label']).take(3), ['unnamed', 'Terms', 'slider']);
    expect(ui.last['label'], 'outside');
    expect(ui.last['page'], contains('Delete the list?'));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a page that only drops the focus is no button', (t) async {
    allow();
    await start(
      t,
      GestureDetector(
        onTap: () {},
        child: page(const Center(child: Text('Nothing here'))),
      ),
    );
    await t.tap(find.text('Nothing here'));
    expect(lines('ui').single, containsPair('dead', true));
    expect(lines('ui').single, containsPair('label', 'Nothing here'));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a double tap makes a button, a pull does not', (t) async {
    allow();
    await start(
      t,
      page(
        Column(
          children: [
            GestureDetector(onDoubleTap: () {}, child: const Text('Twice')),
            GestureDetector(
              onVerticalDragEnd: (_) {},
              child: const Text('Pull'),
            ),
          ],
        ),
      ),
    );
    await t.tap(find.text('Twice'));
    await t.tap(find.text('Pull'));
    expect(lines('ui').map((l) => l['dead'] ?? false), [false, true]);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a swipe has both ends; a cancelled one is nothing', (t) async {
    allow();
    await start(t, page(ListView(children: const [SizedBox(height: 2000)])));
    await t.dragFrom(const Offset(200, 500), const Offset(0, -300));
    expect(lines('touch').single, containsPair('to', {'x': 200, 'y': 200}));
    final g = await t.startGesture(const Offset(200, 300));
    await g.cancel();
    expect(lines('ui'), isEmpty);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('the tab belongs to the name of the page', (t) async {
    allow();
    await start(
      t,
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Music')),
          bottomNavigationBar: NavigationBar(
            destinations: const [
              NavigationDestination(icon: Icon(Icons.list), label: 'Songs'),
              NavigationDestination(icon: Icon(Icons.person), label: 'Artists'),
            ],
          ),
        ),
      ),
    );
    expect(lines('window').single['title'], startsWith('Music'));
  });

  test('a code sent to him is hidden like a password', () {
    EditableText f({TextInputType? type, Iterable<String>? hints}) =>
        EditableText(
          controller: TextEditingController(),
          focusNode: FocusNode(),
          style: const TextStyle(),
          cursorColor: Colors.red,
          backgroundCursorColor: Colors.red,
          keyboardType: type,
          autofillHints: hints,
        );
    expect(hides(f()), isFalse);
    expect(hides(f(type: TextInputType.visiblePassword)), isTrue);
    expect(hides(f(hints: [AutofillHints.newPassword])), isTrue);
    expect(hides(f(hints: [AutofillHints.oneTimeCode])), isTrue);
    expect(tidy('a\n\uE000b${'c' * 99}'), hasLength(80));
  });
}
