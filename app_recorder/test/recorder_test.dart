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

  testWidgets('without the switch of the PC nothing is recorded', (t) async {
    await start(
      t,
      page(TextButton(onPressed: () {}, child: const Text('Add'))),
    );
    await t.tap(find.text('Add'));
    await t.pump(const Duration(seconds: 5));
    expect(dir.listSync(), isEmpty);
    expect(taken, 0);
  });

  testWidgets('the switch counts from the next time the app opens', (t) async {
    await start(t, page(const SizedBox()));
    allow();
    away(t);
    state(t, AppLifecycleState.inactive);
    state(t, AppLifecycleState.resumed);
    await t.pump();
    expect(lines().map((l) => l['kind']), ['start', 'window']);
    away(t);
    expect(lines().last['kind'], 'leave');
    File('${dir.path}/on').deleteSync();
    state(t, AppLifecycleState.inactive);
    state(t, AppLifecycleState.resumed);
    await t.pump();
    expect(lines('start'), hasLength(1));
  });

  testWidgets('a hidden display is not him', (t) async {
    allow();
    display = 7;
    await start(t, page(const SizedBox()));
    expect(lines(), isEmpty);
  });

  testWidgets('a test may record a hidden display', (t) async {
    allow({'displays': 'all'});
    display = 7;
    await start(t, page(const SizedBox()));
    expect(lines(), isNotEmpty);
  });

  testWidgets('typed text is one line with the name of its field', (t) async {
    allow();
    await start(
      t,
      page(
        const Column(
          children: [
            TextField(
              key: Key('a'),
              decoration: InputDecoration(labelText: 'What to buy'),
            ),
            TextField(key: Key('b')),
          ],
        ),
      ),
    );
    await t.tap(find.byKey(const Key('a')));
    await t.pump();
    await t.enterText(find.byKey(const Key('a')), 'mi');
    await t.enterText(find.byKey(const Key('a')), 'milk');
    await t.pump(Recorder.pause);
    await t.enterText(find.byKey(const Key('b')), 'two');
    await t.pump();
    away(t);
    final text = lines('text');
    expect(text.map((l) => l['text']), ['milk', 'two']);
    expect(text.first['view'], 'What to buy');
    expect(text.last['view'], field);
    expect(lines('ui').single['label'], 'What to buy');
  });

  testWidgets('a password is never there, nor its page', (t) async {
    allow({'secret': r'\b(sign|log) ?in\b'});
    await start(t, page(const TextField(obscureText: true), title: 'Account'));
    await t.enterText(find.byType(TextField), 'hunter2');
    await t.pump(Recorder.pause);
    final before = taken;
    await t.tap(find.byType(TextField));
    await t.pump(const Duration(seconds: 5));
    expect(taken, before);
    await t.pumpWidget(page(const TextField(key: Key('n')), title: 'Log in'));
    await t.enterText(find.byType(TextField), 'kuhy');
    await t.pump(Recorder.pause);
    // Leaving the page does not tell what was typed there.
    await t.enterText(find.byType(TextField), 'kuhy2');
    await t.pumpWidget(page(const SizedBox(), title: 'Home'));
    await t.pump(const Duration(seconds: 5));
    expect(lines('text'), isEmpty);
    expect(lines('ui'), isEmpty);
    expect(lines('window').last['title'], 'Home');
    expect(jsonEncode(lines()), isNot(contains('og in')));
  });

  testWidgets('of some apps only the time counts', (t) async {
    allow({'only': 'time'});
    await start(
      t,
      page(TextButton(onPressed: () {}, child: const Text('Add'))),
    );
    await t.tap(find.text('Add'));
    await t.pump(const Duration(seconds: 61));
    expect(lines().map((l) => l['kind']).toSet(), {'start', 'window', 'alive'});
    expect(taken, 0);
  });

  testWidgets('only a screen that changed gets a picture', (t) async {
    allow();
    await start(t, page(const SizedBox()));
    expect(shots(), 1);
    await t.pump(Recorder.every);
    await t.pump(Recorder.every);
    image = 9;
    await t.pumpWidget(page(const Text('new')));
    await t.pump(Recorder.every);
    final n = taken;
    final kept = shots();
    onPicture = () => away(t); // he left while it was taken
    await t.pumpWidget(page(const Text('newer')));
    await t.pump(Recorder.every);
    expect(taken, n + 1);
    expect(shots(), kept);
  });

  testWidgets('no picture of a video, no trace of a web page', (t) async {
    allow();
    await start(t, page(const Texture(textureId: 1)));
    await t.pump(Recorder.every);
    expect(taken, 0);
    final c = _View();
    await t.pumpWidget(
      page(
        PlatformViewSurface(
          controller: c,
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
          gestureRecognizers: const {},
        ),
      ),
    );
    await t.pump(Recorder.every);
    await t.tapAt(const Offset(300, 300));
    await t.pump(const Duration(seconds: 1));
    expect(taken, 0);
    expect(lines('ui'), isEmpty);
    expect(lines('window').last['title'], '');
  });

  testWidgets('a fault ends the recording, not the app', (t) async {
    allow();
    await start(
      t,
      page(TextButton(onPressed: () {}, child: const Text('Add'))),
    );
    Directory('${dir.path}/shots').deleteSync(recursive: true);
    await t.pumpWidget(page(const Text('new')));
    await t.pump(Recorder.every);
    await t.pump();
    expect(lines().last['kind'], 'broken');
    await t.tapAt(const Offset(300, 300));
    expect(lines().last['kind'], 'broken');
  });

  testWidgets('a full disk and a switch nobody can read are quiet', (t) async {
    await start(t, page(const SizedBox()));
    File('${dir.path}/on').writeAsStringSync('{');
    away(t);
    state(t, AppLifecycleState.inactive);
    state(t, AppLifecycleState.resumed);
    await t.pump();
    allow();
    away(t);
    state(t, AppLifecycleState.inactive);
    state(t, AppLifecycleState.resumed);
    await t.pump();
    Directory('${dir.path}/log').deleteSync(recursive: true);
    await t.tapAt(const Offset(300, 300));
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('it waits for the app to start Flutter', (t) async {
    final calls = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.kuhy.app_recorder'),
      (call) async {
        calls.add(call.method);
        if (call.method == 'picture') return Uint8List(1);
        return {'dir': dir.path, 'app': 'a', 'display': 0};
      },
    );
    allow();
    final real = AppRecorder.ready;
    addTearDown(() => AppRecorder.ready = real);
    AppRecorder.ready = () => false;
    AppRecorder.registerWith();
    await t.pump(const Duration(minutes: 3));
    expect(calls, isEmpty);
    AppRecorder.ready = real;
    AppRecorder.registerWith();
    await t.pumpWidget(page(const SizedBox()));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 3));
    expect(calls.toSet(), {'where', 'picture'});
    away(t);
  });
}

class _View extends PlatformViewController {
  @override
  int get viewId => 1;
  @override
  Future<void> clearFocus() async {}
  @override
  Future<void> dispatchPointerEvent(PointerEvent event) async {}
  @override
  Future<void> dispose() async {}
}
