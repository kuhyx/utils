/// Runs the same commands with the live Python twin, for as long as it exists.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/day_pool.dart';
import 'package:freedays/freedays.dart';
import 'package:python_compat/python_compat.dart';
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

/// The pool without the times on its clocks.
Object? shape(Home home) => !home.poolFile.existsSync()
    ? null
    : switch (jsonDecode(home.poolFile.readAsStringSync())) {
        final Map<String, Object?> pool => pool.map((id, record) {
          final json = record! as Map<String, Object?>;
          return MapEntry(id, {
            ...json,
            'fields': (json['fields']! as Map<String, Object?>).map(
              (name, pair) => MapEntry(name, (pair! as List).first),
            ),
          });
        }),
        final other => other,
      };

/// Into how many suites the commands go.
const int _parts = 4;

/// The commands of one [part]: `twin_<part>_test.dart` share them out, and run
/// side by side.
void twinTests(int part) {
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

    final random = Random(656 * _parts + part);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    final today = Day.of(DateTime.now());
    final temp = Directory.systemTemp.createTempSync('freedays_twin');
    addTearDown(() => temp.deleteSync(recursive: true));
    final base = Directory('${temp.path}/base');
    final python = Home(Directory('${temp.path}/python'));
    final dart = Home(Directory('${temp.path}/dart'));

    Record oddRecord(String id, List<String> nodes) {
      Hlc clock() => Hlc(
        wallTimeMs: 1760000000000 + random.nextInt(1 << 30) * 32,
        counter: random.nextInt(9),
        nodeId: pick(nodes),
      );
      return Record(
        id: id,
        deleted: random.nextInt(12) == 0,
        fields: {
          if (random.nextInt(15) > 0)
            'state': (pick(['free', 'free', 'cleared', 'sick', 1]), clock()),
          if (random.nextInt(9) > 0)
            'consumed': (
              pick([true, false, false, 0, 1, 0.0, '', 'x', null, <int>[], {}]),
              clock(),
            ),
          'actor': (pick<Object?>(['a', null]), clock()),
          'reason': ('zażółć', clock()),
        },
      );
    }

    void newBase() {
      if (base.existsSync()) base.deleteSync(recursive: true);
      const node = '0c91903c-6c2e-47f3-8d0b-3be748002c7d';
      final home = Home(base)
        ..writePool(
          logToJson({
            for (var i = random.nextInt(70); i > 0; i--)
              if (today + (random.nextInt(60) - 20) case final day)
                '$day': oddRecord(
                  pick(['$day', '$day', '$day', ' $day ', 'junk']),
                  [node, 'phone'],
                ),
          }),
        );
      if (random.nextBool()) {
        home.days.pool.file('device_id').writeAsStringSync('$node\n');
      }
      home.sick.file('sick_days.json')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          random.nextInt(8) == 0
              ? 'broken'
              : logToJson({
                  for (var i = 0; i < 6; i++)
                    if (today + i case final day)
                      '$day': oddRecord('$day', ['phone']),
                }),
        );
    }

    String day() => switch (random.nextInt(9)) {
      0 => 'today',
      1 => ' Tomorrow ',
      2 => pick(["it's", '2026-02-30', '', 'ż', '20270105', '2027-W02-3']),
      _ => '${today + (random.nextInt(45) - 8)}',
    };
    List<String> command() => switch (random.nextInt(8)) {
      0 => ['status'],
      1 => ['status', '--year', '${today.year + random.nextInt(3) - 1}'],
      2 => ['check'],
      3 => ['check', day()],
      4 || 5 => ['mark', day(), if (random.nextBool()) '--reason=a "b" ż'],
      _ => ['release', day()],
    };

    for (var step = 0; step < 1500 / _parts; step++) {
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
      expect(got, (code, out, err), reason: '$step $argv');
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
          jsonEncode(shape(home)).replaceAll(RegExp('[0-9a-f-]{36}'), 'ID');
      expect(pool(dart), pool(python), reason: '$step $argv');
      copyInto((random.nextBool() ? dart : python).folder, base);
    }
    await process.stdin.close();
    expect(await process.exitCode, 0, reason: await errors);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
