/// Runs the same commands with the live Python twin, for as long as it exists.
@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/day_pool.dart';
import 'package:sickdays/sickdays.dart';
import 'package:test/test.dart';

import 'support.dart';

void copyInto(Directory from, Directory to) {
  if (to.existsSync()) to.deleteSync(recursive: true);
  to.createSync(recursive: true);
  for (final item in from.listSync(recursive: true)) {
    final path = '${to.path}${item.path.substring(from.path.length)}';
    if (item is Directory) Directory(path).createSync(recursive: true);
    if (item is File) {
      File(path).parent.createSync(recursive: true);
      item.copySync(path);
    }
  }
}

/// The pool without the times on its clocks; the text of a broken one.
Object? shape(Home home) {
  final text = home.poolFile.readAsStringSync();
  try {
    return {
      for (final MapEntry(:key, :value) in logFromJson(text).entries)
        key: (
          value.deleted,
          [
            for (final MapEntry(key: name, value: (field, clock))
                in value.fields.entries)
              (name, jsonEncode(field), clock.counter),
          ]..sort((a, b) => a.$1.compareTo(b.$1)),
        ),
    }.toString();
  } on Object {
    return text;
  }
}

void main() {
  test('each command answers as Python does', () async {
    final twin = File('test/twin_driver.py').absolute;
    final root = twin.parent.parent.parent.path;
    final process = await Process.start(
      'python3',
      [twin.path],
      environment: {
        'PYTHONPATH': [
          for (final name in ['freedays', 'sickdays', 'crdt-sync'])
            '$root/$name',
          '$root/kuhy_credit',
        ].join(':'),
      },
    );
    final errors = process.stderr.transform(utf8.decoder).join();
    final answers = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    addTearDown(process.kill);

    final random = Random(656);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    final today = Day.of(DateTime.now());
    final temp = Directory.systemTemp.createTempSync('sickdays_twin');
    addTearDown(() => temp.deleteSync(recursive: true));
    final base = Directory('${temp.path}/base');
    final python = Home(Directory('${temp.path}/python'));
    final dart = Home(Directory('${temp.path}/dart'));

    Record oddRecord(String id, List<String> nodes, String state) {
      Hlc clock() => Hlc(
        wallTimeMs: 1760000000000 + random.nextInt(1 << 30) * 90,
        counter: random.nextInt(9),
        nodeId: pick(nodes),
      );
      final same = random.nextBool() ? clock() : null;
      return Record(
        id: id,
        deleted: random.nextInt(12) == 0,
        fields: {
          if (random.nextInt(15) > 0)
            'state': (
              pick([state, state, state, 'cleared', 1]),
              same ?? clock(),
            ),
          if (random.nextInt(4) > 0)
            'keep': (
              pick<Object?>([
                <String>[],
                ['book', 'diet'],
                ['later', 'alarm'],
                ['workout', 'workout', 'focus'],
                'book',
                [1],
                null,
                {'book': true},
              ]),
              same ?? clock(),
            ),
          'actor': (pick<Object?>(['a', null]), clock()),
          'later': ('zażółć', clock()),
        },
      );
    }

    void newBase() {
      if (base.existsSync()) base.deleteSync(recursive: true);
      const node = '0c91903c-6c2e-47f3-8d0b-3be748002c7d';
      final home = Home(base)
        ..writePool(
          random.nextInt(9) == 0
              ? pick(['broken', '[]', '', '{"$today": 1}'])
              : logToJson({
                  for (var i = random.nextInt(25); i > 0; i--)
                    if (today + (random.nextInt(20) - 6) case final day)
                      if (random.nextInt(9) == 0)
                        'junk $i': oddRecord('junk $i', ['phone'], 'sick')
                      else
                        '$day': oddRecord('$day', [node, 'phone'], 'sick'),
                }),
        );
      if (random.nextBool()) {
        home.days.pool.file('device_id').writeAsStringSync('$node\n');
      }
      home.free.file('free_days.json')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          logToJson({
            for (var i = 0; i < 6; i++)
              if (today + i case final day)
                '$day': oddRecord('$day', ['phone'], 'free'),
          }),
        );
    }

    String day() => switch (random.nextInt(9)) {
      0 => 'today',
      1 => ' Tomorrow ',
      2 => pick(["it's", '2026-02-30', '', 'ż', '20270105']),
      _ => '${today + (random.nextInt(20) - 6)}',
    };
    String locker() => pick(Locker.values).name;
    List<String> command() => switch (random.nextInt(9)) {
      0 => ['list'],
      1 => ['check'],
      2 => ['check', day()],
      3 => ['check', day(), '--locker', locker()],
      4 => ['add'],
      5 => ['add', day(), for (; random.nextBool();) '--keep=${locker()}'],
      6 => ['remove', day()],
      7 => ['keep', day(), for (; random.nextBool();) locker()],
      _ => ['add', '--keep', locker(), day()],
    };

    for (var step = 0; step < 1500; step++) {
      if (step % 15 == 0) newBase();
      final argv = command();
      copyInto(base, python.folder);
      copyInto(base, dart.folder);
      dart.now = DateTime.now();
      process.stdin.writeln(
        jsonEncode({'home': python.folder.path, 'argv': argv}),
      );
      final got = await dart.run(argv);
      if (!await answers.moveNext()) fail(await errors);
      final [code, out, err, genuine] =
          jsonDecode(answers.current) as List<Object?>;
      // The two parsers word a broken file each in its own way.
      final broken = got.$3.contains('sick_days.json is broken: ');
      expect('$err'.contains('is corrupt: '), broken, reason: '$step $argv');
      expect(
        (got.$1, got.$2, broken ? '' : got.$3),
        (code, out, broken ? '' : err),
        reason: '$step $argv',
      );
      expect(genuine, everyElement(isTrue));
      for (final line in dart.trail) {
        expect(await dart.days.pool.isGenuine(line), isTrue);
      }
      List<Object?> trail(Home home) => [
        for (final line in home.trail)
          '${{...line}..removeWhere((key, _) => key == 'at' || key == 'hmac')}'
              .replaceAll(RegExp('[0-9a-f-]{36}'), 'ID'),
      ];
      expect(trail(dart), trail(python), reason: '$step $argv');
      String pool(Home home) =>
          '${shape(home)}'.replaceAll(RegExp('[0-9a-f-]{36}'), 'ID');
      expect(pool(dart), pool(python), reason: '$step $argv');
      copyInto((random.nextBool() ? dart : python).folder, base);
    }
    await process.stdin.close();
    expect(await process.exitCode, 0, reason: await errors);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
