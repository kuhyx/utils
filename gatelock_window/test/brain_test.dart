import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';

void main() {
  late StreamController<List<int>> input;
  late List<String> written;
  late List<String> warned;
  late int gone;
  late Brain brain;

  setUp(() {
    input = StreamController();
    written = [];
    warned = [];
    gone = 0;
    brain = Brain(
      input.stream,
      write: written.add,
      onGone: () => gone++,
      warn: warned.add,
    );
  });

  Future<void> hear(String text) async {
    input.add(utf8.encode(text));
    await pumpEventQueue();
  }

  test('shows the newest state', () async {
    var changes = 0;
    brain.addListener(() => changes++);
    expect(brain.state, isEmpty);
    await hear('{"state": {"title": "Zażółć"}}\n{"state": {"ti');
    await brain.ready;
    expect(brain.state, {'title': 'Zażółć'});
    await hear('tle": "B"}}\n');
    expect(brain.state, {'title': 'B'});
    expect(changes, 2);
  });

  test('goes on after a line that it does not understand', () async {
    await hear('nonsense\n{"else": 1}\n{"state": {"a": 1}}\n');
    expect(warned, hasLength(2));
    expect(brain.state, {'a': 1});
    expect(gone, 0);
  });

  test('tells what the user did, a line for each', () {
    brain
      ..say('work')
      ..say('send', {'text': 'a\nb'});
    expect(written, ['{"event":"work"}', r'{"event":"send","text":"a\nb"}']);
  });

  test('ends once when it is told to, and hears nothing after', () async {
    await hear('{"close": true}\n{"state": {"a": 1}}\n');
    await input.close();
    await pumpEventQueue();
    expect(gone, 1);
    expect(brain.gone, isTrue);
    expect(brain.state, isEmpty);
    await brain.ready;
  });

  test('ends when the other program is no more', () async {
    await input.close();
    await brain.ready;
    expect(gone, 1);
  });

  test('ends when the line is broken', () async {
    input.addError(const FormatException('cut'));
    await brain.ready;
    expect(gone, 1);
    expect(warned.single, contains('cut'));
  });
}
