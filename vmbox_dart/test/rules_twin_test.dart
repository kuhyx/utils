/// Random registers, event logs and console bytes: the same answers as the
/// Python modules of the shell twin.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';
import 'package:vmbox/src/alarm.dart';
import 'package:vmbox/src/serial.dart';
import 'package:vmbox/src/verdict.dart';

final int _seed = int.parse(Platform.environment['SEED'] ?? '1');

void main() {
  final random = Random(_seed);
  T one<T>(List<T> of) => of[random.nextInt(of.length)];

  /// What Python says to each of [asked].
  Future<List<Object?>> python(List<Object?> asked) async {
    final process = await Process.start('python3', [
      'test/twin_driver.py',
      '${Directory.current.parent.path}/vmbox/lib',
    ]);
    final errors = process.stderr.transform(utf8.decoder).join();
    final said = process.stdout.transform(utf8.decoder).join();
    asked.map(jsonEncode).forEach(process.stdin.writeln);
    await process.stdin.close();
    expect(await process.exitCode, 0, reason: await errors);
    return const LineSplitter().convert(await said).map(jsonDecode).toList();
  }

  test('alarms', () async {
    int bcd(int below) {
      final number = random.nextInt(below);
      return number ~/ 10 * 16 + number % 10;
    }

    final asked = [
      for (var count = 0; count < 300; count++)
        (
          1790845313 + random.nextInt(1000000),
          {
            'sec': one([bcd(60), random.nextInt(60), random.nextInt(256)]),
            'min': one([bcd(60), random.nextInt(60), random.nextInt(256)]),
            'hour': one([
              ...[bcd(24), random.nextInt(24), random.nextInt(256)],
              0x80 | bcd(13),
            ]),
            'reg_b': random.nextInt(256),
          },
          one([null, random.nextInt(65536)]),
        ),
    ];
    final answers = await python([
      for (final (now, regs, power) in asked)
        [
          'alarm',
          [now, regs, power],
        ],
    ]);
    for (final (place, (now, regs, power)) in asked.indexed) {
      final alarm = Alarm(now, regs, power);
      expect(
        [alarm.isOn, alarm.canWake, alarm.isArmed, alarm.at],
        answers[place],
        reason: '$now $regs $power',
      );
    }
  });

  test('the last stop', () async {
    final asked = [
      for (var count = 0; count < 500; count++)
        [
          for (var lines = random.nextInt(6); lines > 0; lines--)
            one([
              ...['', 'not json', '[1]', '7', '{"event": 3}', '{"data": {}}'],
              ...['{"event": "POWERDOWN"}', '{"event": "SUSPEND_DISK"}  '],
              ...['{"event": "GUEST_PANICKED"}', '{"event": "SHUTDOWN"}'],
              for (final data in [
                ...['', '"guest": true', '"guest": false'],
                ...['"reason": ""', '"guest": true, "reason": "guest-reset"'],
                '"guest": true, "reason": "guest-shutdown"',
                '"guest": false, "reason": "host-signal"',
              ])
                '{"event": "SHUTDOWN", "data": {$data}}',
            ]),
        ],
    ];
    final answers = await python([
      for (final lines in asked) ['stop', lines],
    ]);
    for (final (place, lines) in asked.indexed) {
      expect(lastStop(lines), answers[place], reason: lines.join('\n'));
    }
  });

  test('the bytes of a console', () async {
    final asked = [
      for (var count = 0; count < 500; count++)
        [
          for (var parts = random.nextInt(9); parts > 0; parts--)
            ...one([
              ...[utf8.encode('zażółć \u{1F600}'), utf8.encode('a b]; \r\n')],
              ...[utf8.encode('\x1b[0;1m'), utf8.encode('\x1b[?2004h')],
              utf8.encode('\x1b]3008;start=1;x\x07'),
              utf8.encode(r']3008;end=1\'),
              ...[utf8.encode('\x1b]3008;cut'), utf8.encode('\x1b')],
              [random.nextInt(256), random.nextInt(256)],
            ]),
        ],
    ];
    final answers = await python([
      for (final bytes in asked) ['console', bytes],
    ]);
    for (final (place, bytes) in asked.indexed) {
      expect(cleanConsole(bytes), answers[place], reason: '$bytes');
    }
  });
}
