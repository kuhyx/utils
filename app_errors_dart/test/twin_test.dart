/// Runs the same reports through the live Python twin, for as long as it
/// exists: same ids, same state file, same reports, same requests.
@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app_errors/app_errors.dart';
import 'package:app_errors/src/origin.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Random reports, the same for a seed.
class Fuzz {
  Fuzz(int seed) : random = Random(seed);

  final Random random;

  T pick<T>(List<T> from) => from[random.nextInt(from.length)];

  bool chance(int percent) => random.nextInt(100) < percent;

  List<T> some<T>(List<T> from, int most) => [
    for (var i = random.nextInt(most + 1); i > 0; i--) pick(from),
  ];

  String text() => some([
    'Bad state',
    ': ',
    'FormatException',
    'Unhandled error: ',
    'ValueError',
    'Ąż€Error',
    r'A$b_Exception',
    ' ',
    '\n',
    '\t',
    '\u00a0',
    '\u001c',
    '\u2028',
    '12',
    '4.5',
    '٣',
    '3f2a9c1d00ff',
    'DEADBEEF1',
    'deadbeef',
    '123e4567-e89b-12d3-a456-426614174000',
    'https://x.y/z?a=1',
    '<url>',
    'Null check operator',
    'żółw',
    '😀',
    '_',
    '"',
    r'\',
    '|',
    'x' * 70,
  ], 9).join();

  Object? scalar() =>
      pick([null, true, false, 0, -3, 7, 1.5, 1e20, 12345678901234, '']);

  Object? junk() => pick([
    scalar(),
    scalar(),
    <Object?>[],
    <String, Object?>{},
    [1, 'a', null, true],
    {'a': 1.0, "it's": null},
  ]);

  String frame() => pick([
    '#0 List.first (dart:core/list.dart:12:3)',
    '#1 Reader.open (package:todo/reader.dart:${random.nextInt(99)}:7)',
    '  #12   Home.build (package:tk-app/home.dart:3) ',
    '#2 R.r (package:crdt_sync_flutter/src/errors/error_reporter.dart:5:1)',
    'gatelock/error_report.py:40 in hook',
    'gate/ui.py:${random.nextInt(99)} in żółw',
    'res://addons/app_errors/error_reporter.gd:9 in _log',
    'res://scripts/car.gd:77 in _ready',
    '',
  ]);

  String time() =>
      '2026-12-${10 + random.nextInt(20)}T10:0${random.nextInt(10)}'
      ':00${pick(['', '.123456'])}Z';

  Map<String, Object?> entry() {
    final entry = <String, Object?>{
      'at': time(),
      'kind': pick([
        'perf.slow',
        'perf.slow',
        'pc.overload',
        'uncaught.flutter',
        'uncaught.flutter',
        'uncaught.python',
        'ui.snackbar',
      ]),
      if (chance(90))
        'error': chance(50) ? pick(['Bad state: x', 'e']) : text(),
      if (chance(70))
        'stack': [for (var i = random.nextInt(7); i > 0; i--) frame()],
      if (chance(50))
        'repo': pick(['kuhyx/todo', 'a/b', 'a b/c', 'a/b/c', 'ż/ó', '']),
      if (chance(40)) 'route': pick(['/', '/reader/:id', '']),
      if (chance(50)) 'operation': pick(['load', 'reader.open', '']),
      if (chance(60)) 'build': random.nextInt(9),
      if (chance(50)) 'version': pick(['1.0', '2.0-ż', '']),
      if (chance(60)) 'durationMs': random.nextInt(9000),
      if (chance(30)) 'pcStalledMs': random.nextInt(900),
      if (chance(30)) 'mark': pick(['res://', 'gate/', '']),
    };
    if (chance(15)) {
      final key = pick(entry.keys.toList());
      // A list or an object as a text gives JSON here and a `repr` in Python.
      const texts = {'kind', 'error', 'route', 'operation'};
      entry[key] = texts.contains(key) ? scalar() : junk();
    }
    if (chance(5)) entry.remove(pick(entry.keys.toList()));
    return entry;
  }

  String app() => pick(['todo', 'tk-app', 'gate', 'kartka', 'a_1']);

  /// The lines of one spool file, the broken ones too.
  String spoolFile() {
    const broken = ['not json', '', '[]', '{"a": NaN}', '3', '{"at": "x"'];
    final lines = [
      for (var i = random.nextInt(6); i > 0; i--)
        if (chance(90)) jsonEncode(entry()) else pick(broken),
    ];
    return lines.join(pick(['\n', '\n', '\r\n'])) + pick(['', '\n']);
  }

  Object? database() => chance(4)
      ? junk()
      : {
          for (final app in some([
            'todo',
            'kartka',
            'zeta',
            'Bad Key',
            '-x',
          ], 4))
            app: chance(8)
                ? junk()
                : {
                    'data': 1,
                    if (chance(90))
                      'errors': chance(5)
                          ? junk()
                          : {
                              for (final device in some(['d1', 'pc', 'Ż'], 3))
                                device: chance(5)
                                    ? junk()
                                    : {
                                        for (
                                          var i = random.nextInt(4);
                                          i > 0;
                                          i--
                                        )
                                          'e${random.nextInt(30)}': chance(95)
                                              ? entry()
                                              : junk(),
                                      },
                            },
                  },
        };
}

/// The Python twin, one call at a time.
class Python {
  Python._(this._process)
    : _answers = StreamIterator(
        _process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );

  static Future<Python> start() async {
    final process = await Process.start(
      '/usr/bin/python3',
      ['test/twin_driver.py'],
      environment: {'PYTHONPATH': '../app_errors', 'PYTHONUTF8': '1'},
    );
    process.stderr.transform(utf8.decoder).listen(stderr.write);
    return Python._(process);
  }

  final Process _process;
  final StreamIterator<String> _answers;

  Future<Object?> call(String op, Map<String, Object?> arguments) async {
    _process.stdin.writeln(jsonEncode({'op': op, ...arguments}));
    if (!await _answers.moveNext()) throw StateError('the Python twin died');
    return jsonDecode(_answers.current);
  }

  void stop() => _process.kill();
}

/// Python and Dart have other names for the same failure: only whether the
/// server said no is compared word by word.
String? _plain(Object? error) =>
    (error as String?)?.replaceFirst(RegExp(r'(?<=: )(?!HTTP)\w+$'), 'failed');

void main() {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '60');
  late Python python;
  late Directory temp;

  setUpAll(() async {
    python = await Python.start();
    temp = Directory.systemTemp.createTempSync('app_errors_twin');
  });
  tearDownAll(() {
    python.stop();
    temp.deleteSync(recursive: true);
  });

  test('one report has the same signature', () async {
    final fuzz = Fuzz(seed);
    for (var i = 0; i < rounds * 50; i++) {
      final (entry, app) = (fuzz.entry(), fuzz.app());
      final Signature(:id, :type, :message, :where) = Signature.of(
        // As it comes off the wire.
        jsonDecode(jsonEncode(entry)) as Map<String, Object?>,
        app: app,
      );
      expect(
        [id, type, message, where],
        await python.call('signature', {'entry': entry, 'app': app}),
        reason: 'SEED=$seed $app ${jsonEncode(entry)}',
      );
    }
  });

  test('a remote has the same slug', () async {
    final fuzz = Fuzz(seed);
    for (var i = 0; i < rounds * 20; i++) {
      final url =
          fuzz.pick(['https://', 'http://', 'git@', 'ssh://git@', ' ', '']) +
          fuzz.pick(['', 'me@', 'a:b@']) +
          fuzz.pick(['github.com/', 'github.com:', 'github.com:22/', 'x.io/']) +
          fuzz.pick(['a/b', 'a/b.git', 'Ż/b.c', 'a', 'a/b/c', 'a /b', '/b']) +
          fuzz.pick(['', '/', '.git', '.git/', '\n']);
      expect(
        slugFromUrl(url),
        await python.call('slug', {'url': url}),
        reason: jsonEncode(url),
      );
    }
  });

  test('runs leave the same files, answers and requests', () async {
    final fuzz = Fuzz(seed);
    final sources = Directory('${temp.path}/src')..createSync();
    makeCheckout(
      Directory('${sources.path}/gate'),
      'git@github.com:Sepci0/codename-game.git',
    );
    makeCheckout(Directory('${sources.path}/a_1'), null);
    final database = await FakeDatabase.start();
    addTearDown(database.close);

    for (var round = 0; round < rounds; round++) {
      final ours = Directory('${temp.path}/dart$round')..createSync();
      final theirs = Directory('${temp.path}/python$round')..createSync();
      final paths = pathsIn(ours, sources);
      for (var step = 0; step < 8; step++) {
        final reason = 'SEED=$seed round $round step $step';
        for (var i = fuzz.random.nextInt(4); i > 0; i--) {
          final name = '${fuzz.pick([fuzz.app(), 'Bad Name', '_x'])}.jsonl';
          final text = fuzz.spoolFile();
          for (final root in [ours, theirs]) {
            File('${root.path}/spool/$name')
              ..createSync(recursive: true)
              ..writeAsStringSync(text);
          }
        }
        database.requests.clear();
        database.faults.clear();
        if (fuzz.chance(20)) {
          database.faults[fuzz.random.nextInt(5)] = fuzz.pick([
            (status: 500, body: ''),
            (status: 401, body: '{}'),
            (status: 200, body: '{broken'),
            (status: 200, body: ''),
          ]);
        }
        final data = jsonEncode(fuzz.database());
        database.trees['dart'] = jsonDecode(data);
        database.trees['python'] = jsonDecode(data);
        final (online, keep) = (fuzz.chance(75), fuzz.chance(20));

        final done = await ingest(
          paths,
          online ? database.client('dart') : null,
          keep: keep,
        );
        final twin =
            (await python.call('ingest', {
                  'root': theirs.path,
                  'sources': sources.path,
                  'url': online ? database.url('python') : null,
                  'keep': keep,
                }))!
                as List<Object?>;
        expect(
          [done.merged, _plain(done.rtdbError)],
          [twin.first, _plain(twin.last)],
          reason: reason,
        );
        expect(
          database.requests['dart'],
          database.requests['python'],
          reason: reason,
        );
        expect(
          database.trees['dart'],
          database.trees['python'],
          reason: reason,
        );
        expect(linesIn(ours), linesIn(theirs), reason: reason);

        final app = fuzz.app();
        final report = File('${paths.reports.path}/$app.json');
        final errors = report.existsSync()
            ? (jsonDecode(report.readAsStringSync()) as Map)['errors'] as List
            : const <Object?>[];
        final signature = errors.isEmpty
            ? 'none'
            : (fuzz.pick(errors)! as Map)['signature'] as String;
        final now = fuzz.time();
        final state = ErrorState.load(paths.state);
        final known = state.resolve(app, signature, now: now);
        if (known) {
          await state.save(paths.state);
          await state.writeReports(paths.reports);
        }
        expect(
          known,
          await python.call('resolve', {
            'root': theirs.path,
            'sources': sources.path,
            'app': app,
            'signature': signature,
            'now': now,
          }),
          reason: reason,
        );
        expect(linesIn(ours), linesIn(theirs), reason: '$reason resolve');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
