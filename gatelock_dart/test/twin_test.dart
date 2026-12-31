@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

void main() {
  test('signatures and the evening lockdown are those of Python', () async {
    final twin = File('test/twin_driver.py').absolute;
    final root = twin.parent.parent.parent.path;
    final process = await Process.start(
      'python3',
      [twin.path],
      environment: {
        'PYTHONPATH': [
          for (final name in [
            'gatelock',
            'earned_time',
            'freedays',
            'sickdays',
          ])
            '$root/$name',
        ].join(':'),
      },
    );
    addTearDown(process.kill);
    final errors = process.stderr.transform(utf8.decoder).join();
    final answers = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    Future<Object?> python(Map<String, Object?> ask) async {
      process.stdin.writeln(jsonEncode(ask));
      if (!await answers.moveNext()) fail(await errors);
      return jsonDecode(answers.current);
    }

    final dir = Directory.systemTemp.createTempSync('gatelock_twin');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/file');
    final random = Random(656);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    void ignore(String _) {}

    final integrity = LogIntegrity(keyFile: file, warn: ignore);
    for (var i = 0; i < 300; i++) {
      if (i % 20 == 19) {
        file.deleteSync();
      } else {
        file.writeAsBytesSync([
          for (var n = random.nextInt(8); n > 0; n--)
            pick([0, 9, 10, 11, 12, 13, 28, 32, 65, 133, 160, 255]),
        ]);
      }
      final entry = <String, Object?>{
        for (var n = random.nextInt(5); n > 0; n--)
          pick(['date', 'ż', '😀', 'a"b', '']): pick<Object?>([
            1, 0.1, 1e22, true, null, 'zażółć\n', [1, 'x'], {'b': 1, 'a': 2}, //
          ]),
      };
      final signed = integrity.sign(entry);
      expect(
        signed,
        await python({'call': 'sign', 'path': file.path, 'entry': entry}),
      );
      entry['hmac'] = pick([signed, signed, 'x', '', 5, null]);
      expect(
        integrity.verify(entry),
        await python({'call': 'verify', 'path': file.path, 'entry': entry}),
        reason: '$entry',
      );
      if (!file.existsSync()) file.createSync();
    }

    var evenings = 0;
    for (var i = 0; i < 600; i++) {
      final now = 1767000000 + random.nextInt(31536000);
      final near = now - random.nextInt(30000) + 1500;
      file.writeAsStringSync(
        random.nextInt(5) > 0
            ? '$near\n'
            : pick([
                '',
                'x',
                ' $near ',
                '+$near',
                '-5',
                '1_0',
                '1__0',
                '$near.0',
                'ż',
                '9' * 30,
                '9' * 13,
              ]),
      );
      final locked = eveningLockdownToday(
        stamp: file,
        now: DateTime.fromMillisecondsSinceEpoch(now * 1000),
        warn: ignore,
      );
      if (locked != null) evenings++;
      expect(
        locked == null ? null : locked.millisecondsSinceEpoch ~/ 1000,
        await python({'call': 'night', 'path': file.path, 'now': now}),
        reason: '$now ${file.readAsStringSync()}',
      );
    }
    expect(evenings, greaterThan(60));
  });
}
