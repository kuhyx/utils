/// Gives the same bundles to the live Python twin, for as long as it exists:
/// same tasks, markers and requests to the todo app.
@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:app_errors/src/origin.dart';
import 'package:feedback_inbox/feedback_inbox.dart';
import 'package:feedback_inbox/src/todo.dart' show toolText;
import 'package:test/test.dart';

import 'support.dart';

/// Random bundles, the same for a seed.
class Fuzz {
  Fuzz(int seed) : random = Random(seed);

  final Random random;

  T pick<T>(List<T> from) => from[random.nextInt(from.length)];

  bool chance(int percent) => random.nextInt(100) < percent;

  String text(List<String> parts, int most) =>
      [for (var i = random.nextInt(most + 1); i > 0; i--) pick(parts)].join();

  String words() => text([
    'Too dark',
    'żółw 😀',
    ' ',
    '\n',
    '\n\n',
    '\r\n',
    '\t',
    '\u00a0',
    '\u001c',
    '\u2028',
    '\u0085',
    '"',
    r'\',
    '## ',
    '##\n',
    '### ',
    '- Screenshot',
    '\n- Screenshot',
    'Game `g`, combo `c`',
    '`',
    '\ufeff',
    'x' * 50,
    '😀' * 50,
  ], 8);

  String stamp() =>
      '2026-${pick(['02-28', '10-24', '11-20', '12-31'])}'
      'T0${random.nextInt(3)}-15-09-00${random.nextInt(3)}';

  /// The markdown of a day with a part for some of [stamps].
  String entries(List<String> stamps) => [
    if (chance(20)) words(),
    for (final stamp in stamps)
      if (chance(85))
        [
          '## Feedback ${words()}\n\n${words()}',
          '- Screenshot: /d/$stamp/a.png',
          if (chance(70)) '- Game `${words()}`, combo `b`',
          '${words()}\n',
        ].join('\n'),
  ].join();

  Object? scalar() => pick([null, true, false, 0, 2, 2.0, 1.5, '', 'a', 'żó']);

  String report() => switch (random.nextInt(10)) {
    0 => pick(['', '{', '[]', '3', '{"note": 1}x', '\ufeff{}']),
    1 => jsonEncode({'note': scalar(), 'game': scalar(), 'combo': scalar()}),
    _ => jsonEncode({
      if (chance(90)) 'note': words(),
      if (chance(70)) 'game': pick(['tetris', '', 'Ż']),
      if (chance(70)) 'combo': pick(['a+b', '']),
      'more': 1,
    }),
  };

  String marker() => switch (random.nextInt(6)) {
    0 => pick(['', '{', '[]', '{"task_id": 4, "title": "a"}', 'null']),
    _ => jsonEncode({
      'task_id': pick(['old', 'żó', '']),
      if (chance(90)) 'title': words(),
      if (chance(80)) 'merged': pick([false, true, null, 0, '', <int>[]]),
      if (chance(40)) 'format': pick([1, 2, 2.0, '2', null]),
      if (chance(20))
        'extra': {
          'a': [1, 2.5, 'ż'],
        },
    }),
  };

  String reply() => pick([
    'added new-1',
    'merged into old-1 (kuhyx/a)',
    'appended to old-2',
    'added',
    'added  x',
    'updated',
    'updated it',
    'refused: ${words()}',
    '',
  ]);

  ({int status, String body}) fault() => pick([
    (status: 500, body: ''),
    (status: 401, body: '{}'),
    (status: 200, body: '{broken'),
    (status: 200, body: toolAnswer('no: ${words()}', isError: true)),
  ]);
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
      environment: {'PYTHONPATH': '../feedback_inbox', 'PYTHONUTF8': '1'},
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

/// The two have other words for an error of the disk.
String _plain(Object? why) =>
    '$why'.replaceFirst(RegExp('marker not written: .*'), 'marker');

void main() {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '100');
  late Python python;
  late Directory temp;

  setUpAll(() async {
    python = await Python.start();
    temp = Directory.systemTemp.createTempSync('feedback_inbox_twin');
  });
  tearDownAll(() {
    python.stop();
    Process.runSync('chmod', ['-R', 'u+w', temp.path]);
    temp.deleteSync(recursive: true);
  });

  test('a remote has the same slug', () async {
    for (final url in [
      'https://github.com/Sepci0/codename-game.git',
      'https://me@github.com/a/b/',
      'git@github.com:a/b.git',
      'ssh://git@github.com:22/a/b',
      'https://gitlab.com/a/b',
      '/home/a/b',
    ]) {
      expect(slugFromUrl(url), await python.call('slug', {'url': url}));
    }
  });

  test('an answer of a tool is read the same', () async {
    final fuzz = Fuzz(seed);
    for (var i = 0; i < rounds * 20; i++) {
      final text = fuzz.words();
      final inner = fuzz.pick([
        toolAnswer(text, isError: fuzz.scalar()),
        toolAnswer(text),
        '{"result": {"content": []}}',
        '{"result": {"content": [3]}}',
        '{"result": {"content": [{"text": ${jsonEncode(fuzz.scalar())}}]}}',
        '{"result": []}',
        '{"error": "${i}x"}',
        '[]',
        text,
      ]);
      final body = fuzz.pick([
        inner,
        ' $inner\n',
        'event: message\r\ndata: $inner\r\n\r\n',
        'data: ping\ndata:$inner',
      ]);
      List<Object?> ours;
      try {
        ours = [true, toolText(body)];
      } on TodoException catch (error) {
        ours = [false, error.message];
      }
      expect(
        ours,
        await python.call('said', {'body': body}),
        reason: 'SEED=$seed ${jsonEncode(body)}',
      );
    }
  });

  test('runs make the same tasks, markers and requests', () async {
    final fuzz = Fuzz(seed);
    final sources = Directory('${temp.path}/src')..createSync();
    final checkout = '${sources.path}/codename-game';
    for (final arguments in [
      ['init', '-q', checkout],
      [
        ...['-C', checkout, 'remote', 'add', 'origin'],
        'git@github.com:Sepci0/codename-game.git',
      ],
    ]) {
      expect(Process.runSync('git', arguments).exitCode, 0);
    }
    final server = await FakeTodo.start();
    addTearDown(server.close);

    for (var round = 0; round < rounds; round++) {
      final ours = Directory('${temp.path}/dart$round')..createSync();
      final theirs = Directory('${temp.path}/python$round')..createSync();
      final both = [ours, theirs];
      void write(String path, String text, {bool old = true}) {
        for (final root in both) {
          final file = File('${root.path}/$path')
            ..createSync(recursive: true)
            ..writeAsStringSync(text);
          if (old) age(file);
        }
      }

      if (fuzz.chance(95)) write('token', ' tok\n');
      final locked = <String>{};
      for (var step = 0; step < 4; step++) {
        final reason = 'SEED=$seed round $round step $step';
        for (final repo in ['codename-game', 'b', 'ż']) {
          if (fuzz.chance(40)) continue;
          final folder = 'data/${repo}_binaries';
          if (fuzz.chance(10)) {
            write('$folder/other', '');
            continue;
          }
          final stamps = [
            for (var i = fuzz.random.nextInt(4); i > 0; i--) fuzz.stamp(),
          ];
          for (final stamp in stamps) {
            final bundle = '$folder/feedback/$stamp';
            if (locked.contains(bundle)) continue;
            write('$bundle/log.txt', 'a');
            if (fuzz.chance(90)) {
              write('$bundle/report.json', fuzz.report(), old: fuzz.chance(90));
            }
            if (fuzz.chance(15)) {
              write('$bundle/.inbox-imported.json', fuzz.marker());
            }
            if (fuzz.chance(5)) {
              locked.add(bundle);
              for (final root in both) {
                Process.runSync('chmod', ['a-w', '${root.path}/$bundle']);
              }
            }
          }
          write(
            '$folder/feedback/feedback-2026-11-2${fuzz.random.nextInt(3)}.md',
            fuzz.entries(stamps),
          );
          if (fuzz.chance(10)) write('$folder/feedback/2026-1-1/a', '');
        }
        server.reset();
        if (fuzz.chance(40)) {
          server.replies = [for (var i = 0; i < 6; i++) fuzz.reply()];
        }
        if (fuzz.chance(30)) {
          server.faults[fuzz.random.nextInt(12)] = fuzz.fault();
        }

        // Port 9 is closed.
        String url(String name) =>
            round % 20 == 19 ? 'http://127.0.0.1:9/mcp' : server.url(name);
        final todo = McpTodo(url('dart'), File('${ours.path}/token'));
        final results = await runOnce(
          Directory('${ours.path}/data'),
          Importer(todo, sources),
        );
        todo.close();
        final twin =
            (await python.call('take', {
                  'root': theirs.path,
                  'url': url('python'),
                  'sources': sources.path,
                }))!
                as List<Object?>;
        String line(Object? name, Object? outcome, Object? task, Object? why) {
          final text = _plain(why)
              .replaceAll(ours.path, '')
              .replaceAll(theirs.path, '')
              .replaceFirst(RegExp('(?<=unreachable: ).*'), '');
          return '$name $outcome $task $text';
        }

        expect(
          [
            for (final (:bundle, :outcome, :task, :why) in results)
              line(bundle.path.split('/').last, outcome.name, task, why),
          ],
          [
            for (final result in twin.cast<List<Object?>>())
              line(result[0], result[1], result[2], result[3]),
          ],
          reason: reason,
        );
        expect(
          server.requests['dart'],
          server.requests['python'],
          reason: reason,
        );

        final calls = <List<String>>[];
        final changed = await syncUnits(Paths.under(ours), (arguments) async {
          calls.add(arguments);
          return 0;
        });
        expect(
          [changed, calls],
          await python.call('sync', {'root': theirs.path}),
          reason: reason,
        );
        expect(
          {
            for (final MapEntry(:key, :value) in filesIn(ours).entries)
              key: value.replaceAll(ours.path, ''),
          },
          {
            for (final MapEntry(:key, :value) in filesIn(theirs).entries)
              key: value.replaceAll(theirs.path, ''),
          },
          reason: reason,
        );
      }
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}
