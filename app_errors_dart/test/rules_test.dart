import 'dart:convert';
import 'dart:io';

import 'package:app_errors/app_errors.dart';
import 'package:app_errors/src/origin.dart';
import 'package:test/test.dart';

import 'support.dart';

Map<String, Object?> _crash(String at, {int build = 7, String? repo}) => {
  'repo': ?repo,
  'at': at,
  'kind': 'uncaught.flutter',
  'error': 'Bad state: boom',
  'stack': ['#0 Home.build (package:todo/home.dart:3:1)'],
  'build': build,
  'version': '1.0.0',
};

Map<String, Object?> _freeze(String at, Map<String, Object?> more) => {
  'repo': 'kuhyx/gate',
  'at': at,
  'kind': 'perf.slow',
  'error': 'tk.mainloop waited',
  'operation': 'tk.mainloop',
  'durationMs': 6000,
  ...more,
};

List<Map<String, Object?>> _errors(ErrorState state, String app) =>
    (state.report(app)['errors']! as List).cast();

void main() {
  late Directory temp;
  late Paths paths;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('app_errors');
    paths = pathsIn(temp, Directory('${temp.path}/src'));
  });
  tearDown(() => temp.deleteSync(recursive: true));

  void spool(String name, List<Object?> entries) =>
      File('${paths.spool.path}/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(entries.map((e) => '${jsonEncode(e)}\n').join());

  List<Object?> reported(String app) =>
      (jsonDecode(File('${paths.reports.path}/$app.json').readAsStringSync())
              as Map<String, Object?>)['errors']!
          as List<Object?>;

  List<String> leftInSpool() => [
    if (paths.spool.existsSync())
      for (final file in paths.spool.listSync()) file.uri.pathSegments.last,
  ];

  // Open tickets carry these ids.
  group('signature', () {
    test('a Dart crash keeps the id it had in kartka', () {
      final signature = Signature.of(const {
        'kind': 'uncaught.flutter',
        'error': 'Bad state: no element 42',
        'stack': [
          '#0 List.first (dart:core/list.dart:12:3)',
          '#1 Reader.open (package:kartka/reader/reader.dart:88:7)',
        ],
      }, app: 'kartka');
      expect(signature.id, 'ffcd864656');
      expect(signature.type, 'StateError');
      expect(
        signature.where,
        'Reader.open (package:kartka/reader/reader.dart)',
      );
    });

    test('a slow wait keeps its id, whatever it took', () {
      for (final took in [2100, 9000]) {
        final signature = Signature.of({
          'kind': 'perf.slow',
          'operation': 'reader.open',
          'route': '/reader/:id',
          'durationMs': took,
        }, app: 'kartka');
        expect(signature.id, '29a53e8824');
        expect(signature.message, 'slow wait: reader.open');
      }
    });
  });

  group('state', () {
    void merge(
      ErrorState state,
      String app,
      String id,
      Map<String, Object?> entry,
    ) => expect(
      state.merge(app, id, entry, repoOf: (app) => 'kuhyx/$app'),
      isTrue,
    );

    test('a resolved error opens again with a newer build only', () {
      final state = ErrorState();
      merge(state, 'todo', 'a', _crash('2026-11-17T10:00:00Z'));
      final id = _errors(state, 'todo').single['signature']! as String;
      expect(state.resolve('todo', id, now: '2026-11-17T12:00:00Z'), isTrue);
      expect(_errors(state, 'todo').single['open'], isFalse);
      merge(state, 'todo', 'b', _crash('2026-11-17T13:00:00Z'));
      expect(_errors(state, 'todo').single['open'], isFalse);
      merge(state, 'todo', 'c', _crash('2026-11-17T14:00:00Z', build: 8));
      expect(_errors(state, 'todo').single['open'], isTrue);
    });

    test('without a build a later report opens it again', () {
      final state = ErrorState();
      merge(state, 'tk', 'a', _crash('2026-11-17T10:00:00Z', build: 0));
      final id = _errors(state, 'tk').single['signature']! as String;
      state.resolve('tk', id, now: '2026-11-17T12:00:00Z');
      merge(state, 'tk', 'b', _crash('2026-11-17T11:00:00Z', build: 0));
      expect(_errors(state, 'tk').single['open'], isFalse);
      merge(state, 'tk', 'c', _crash('2026-11-17T13:00:00Z', build: 0));
      expect(_errors(state, 'tk').single['open'], isTrue);
    });

    test('a freeze names the calls it stood in', () {
      final state = ErrorState();
      merge(
        state,
        'gate',
        'a',
        _freeze('2026-12-24T10:00:00Z', {
          'stack': [for (var n = 0; n < 6; n++) 'gate/ui.py:$n in f$n'],
          'pcStalledMs': 700,
        }),
      );
      merge(state, 'gate', 'b', _freeze('2026-12-24T10:01:00Z', const {}));
      expect(
        _errors(state, 'gate').single['detail'],
        'longest wait 6000 ms, the last one stood at gate/ui.py:0 in f0 '
        '< gate/ui.py:1 in f1 < gate/ui.py:2 in f2 < gate/ui.py:3 in f3, '
        'the PC stood still 700 ms of it',
      );
    });

    test('the oldest id goes once too many are remembered', () {
      final state = ErrorState();
      for (var i = 0; i <= 5000; i++) {
        merge(state, 'todo', '$i', _crash('2026-11-17T10:00:00Z'));
      }
      bool again(String id) => state.merge(
        'todo',
        id,
        _crash('2026-11-17T10:00:00Z'),
        repoOf: (app) => app,
      );
      expect(again('5000'), isFalse);
      expect(again('0'), isTrue);
    });
  });

  group('ingest', () {
    test('a dead database leaves the spool its turn', () async {
      spool('tk-app.jsonl', [_crash('2026-11-17T10:00:00Z')]);
      final database = await FakeDatabase.start();
      final client = database.client('x');
      await database.close();
      final done = await ingest(paths, client);
      expect(done.merged, 1);
      expect(done.rtdbError, startsWith('RTDB GET : '));
      // The address holds the sign-in token.
      expect(done.rtdbError, isNot(contains('tok')));
      expect(leftInSpool(), isEmpty);
    });

    test('a report without a repo takes the origin of the checkout', () async {
      makeCheckout(
        Directory('${paths.sources.path}/codename-game'),
        'git@github.com:Sepci0/codename-game.git',
      );
      for (final app in ['codename-game', 'kartka']) {
        spool('$app.jsonl', [_crash('2026-11-17T10:00:00Z')]);
      }
      await ingest(paths, null);
      String repo(String app) =>
          (reported(app).single! as Map)['repo'] as String;
      expect(repo('codename-game'), 'Sepci0/codename-game');
      expect(repo('kartka'), 'kuhyx/kartka');
    });

    // The cases below differ from Python: there each loses reports.

    test('a file left by a run that died does not hide the new one', () async {
      spool('ok.jsonl.ingesting', [_crash('2026-11-17T10:00:00Z')]);
      spool('ok.jsonl', [_crash('2026-11-17T11:00:00Z')]);
      expect((await ingest(paths, null)).merged, 1);
      expect(leftInSpool(), ['ok.jsonl']);
      expect((await ingest(paths, null)).merged, 1);
      expect(leftInSpool(), isEmpty);
      expect((reported('ok').single! as Map)['count'], 2);
    });

    test('a state with broken rows stops the run, the spool stays', () async {
      paths.state
        ..createSync(recursive: true)
        ..writeAsStringSync('{"version": 1, "seen": {}, "apps": {"a": 3}}');
      spool('ok.jsonl', [_crash('2026-11-17T10:00:00Z')]);
      await expectLater(ingest(paths, null), throwsFormatException);
      expect(leftInSpool(), ['ok.jsonl']);
      expect(paths.state.readAsStringSync(), contains('"a": 3'));
    });

    test('a line that is no UTF-8 stops nothing', () async {
      spool('ok.jsonl', [_crash('2026-11-17T10:00:00Z')]);
      File(
        '${paths.spool.path}/ok.jsonl',
      ).writeAsBytesSync([0xff, 0xfe, 0x0a], mode: FileMode.append);
      expect((await ingest(paths, null)).merged, 1);
    });
  });

  group('command', () {
    late StringBuffer out;
    late StringBuffer err;
    setUp(() => (out, err) = (StringBuffer(), StringBuffer()));
    Future<int> run(List<String> arguments) =>
        runIngestCommand(arguments, paths: paths, out: out, err: err);

    test('takes the spool in, then marks an error fixed', () async {
      spool('tk.jsonl', [_crash('2026-11-17T10:00:00Z')]);
      expect(await run(['ingest', '--no-rtdb']), 0);
      expect('$out', 'app-errors: 1 new\n');
      final id = (reported('tk').single! as Map)['signature'] as String;
      expect(await run(['resolve', 'tk', id]), 0);
      expect((reported('tk').single! as Map)['open'], isFalse);
      final state = paths.state.readAsStringSync();
      expect(
        state,
        matches(RegExp(r'"at": "\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{6}Z"')),
      );
    });

    test('says what it does not know', () async {
      expect(await run(['resolve', 'tk', 'missing']), 1);
      expect('$err', 'app-errors: unknown error tk missing\n');
      expect(await run([]), 2);
      expect(await run(['ingest', '--nope']), 2);
      expect(await run(['resolve', 'tk']), 2);
    });
  });

  test('another host than GitHub is no slug', () {
    expect(slugFromUrl('git@github.com:a/b.git'), 'a/b');
    expect(slugFromUrl('https://gitlab.com/a/b'), isNull);
  });
}
