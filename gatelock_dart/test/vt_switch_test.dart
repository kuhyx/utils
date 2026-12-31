@TestOn('linux')
library;

import 'dart:async';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'twin.dart';

void main() {
  late List<String> log;
  setUp(() => log = []);

  final ran = <String>[];
  String? answer;
  String? keyboards;
  late VtSwitch consoles;
  setUp(() {
    ran.clear();
    answer = 'rules: evdev\noptions:       compose:ralt,srvrkeys:none\n';
    keyboards = 'one';
    consoles = VtSwitch(
      run: (program, args) async {
        ran.add([program, ...args].join(' '));
        return answer;
      },
      devices: () => keyboards,
      warn: log.add,
    );
  });

  const off = 'setxkbmap -option srvrkeys:none';
  const ask = 'setxkbmap -query';

  test('off and back', () async {
    await consoles.off();
    await consoles.back();
    await consoles.back();
    expect(ran, [off, 'setxkbmap -option ']);
  });

  test('a check loads no keymap while the keys are off', () async {
    await consoles.off();
    await consoles.keepOff();
    expect(ran, [off, ask]);
  });

  test('a keymap that lost the option is loaded again', () async {
    await consoles.off();
    for (final lost in [null, 'options: compose:ralt\n']) {
      ran.clear();
      answer = lost;
      await consoles.keepOff();
      expect(ran, [ask, off]);
      answer = '';
      await consoles.off();
    }
    expect(log.first, contains('lost'));
  });

  test('a new keyboard, or no list of them, turns the keys off', () async {
    await consoles.off();
    for (final now in ['one two', null]) {
      ran.clear();
      keyboards = now;
      await consoles.keepOff();
      expect(ran, [off]);
    }
  });

  test('a run that failed covers nothing, so the next check runs it', () async {
    answer = null;
    await consoles.off();
    await consoles.keepOff();
    expect(ran, [off, off]);
  });

  test('a late check never turns off keys that were given back', () async {
    await consoles.off();
    ran.clear();
    unawaited(consoles.back());
    await consoles.keepOff();
    expect(ran, ['setxkbmap -option ']);
  });

  test('printed gives the text, and null for any failure', () async {
    expect(await printed('echo', ['a'], warn: log.add), 'a\n');
    expect(await printed('false', const [], warn: log.add), isNull);
    expect(log.single, contains('ended with 1'));
    expect(await printed('no-such-program', const [], warn: log.add), isNull);
    expect(log.last, contains('ended with 127'));
    expect(
      await printed('true', const [], timer: 'no-such-timer', warn: log.add),
      isNull,
    );
    expect(log.last, contains('could not run true'));
  });

  test('the devices are the text of the list', () {
    final home = tempFolder();
    final list = File('${home.path}/devices')..writeAsStringSync('mouse');
    expect(inputDevices(list.path, log.add), 'mouse');
    expect(inputDevices('${list.path}-gone', log.add), isNull);
    expect(log.last, contains('no list of input devices'));
  });
}
