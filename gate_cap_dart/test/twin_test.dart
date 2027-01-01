/// Runs the compiled program and the shell code of fit.sh on the same random
/// command: the same words and the same exit code.
@TestOn('linux')
@Timeout(Duration(minutes: 10))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';

/// `SEED=n` gives other random cases, `ROUNDS=n` more of them.
final int _seed = int.parse(Platform.environment['SEED'] ?? '1');
final int _rounds = int.parse(Platform.environment['ROUNDS'] ?? '60');

/// How many cases run side by side: most of their time they sleep.
const int _side = 6;

final String _utils = Directory.current.parent.path;
final String _fit = '$_utils/gate_cap/fit.sh';

const List<String> _lines = [
  '00:01 +3: a test',
  '00:01 +0: loading a_test.dart',
  '00:02 +3 -1: b',
  '00:02 +3 ~2 -1: b [E]',
  '00:02 +3 ~2: b',
  'x+3 -1: no',
  '00:01 +3 -1: b - did not complete [E]',
  '00:01 +3 -1: loading b_test.dart [E]',
  '  Bad state: Cannot close sink while adding stream.',
  '  Failed to load "b_test.dart":',
  ' FAIL  src/a.test.ts',
  'FAILED tests/test_a.py::test_b',
  '2 FAILURES',
  'does_not_FAIL_here',
  'żFAIL',
  'FAILż FAIL',
  '--- PASS: TestA',
  'PASSED',
  'BYPASS',
  '12 passed in 3 s',
  '0 passed',
  'ok 1 a',
  'not ok 2 b',
  ' not ok 3',
  '....  [ 10%]',
  '..F.x [ 20%]',
  '..F.x [20%] more',
  'sxX',
  'E',
  '.',
  ' ✓ a (3 ms)',
  '',
  'plain words',
  'bytes \x01 and \t a tab',
];

const List<String> _ends = ['\n', '\n', '\n', '\r', '\r\n'];

String _output(Random random) => [
  for (var i = random.nextInt(7); i > 0; i--)
    _lines[random.nextInt(_lines.length)] + _ends[random.nextInt(_ends.length)],
  if (random.nextInt(4) == 0) _lines[random.nextInt(_lines.length)],
].join();

typedef _Case = ({String script, List<String> options, String about});

/// A command that prints, and then ends, sleeps, or prints more when stopped.
_Case _case(Random random) {
  final first = _output(random);
  final last = _output(random);
  final many = random.nextInt(5) == 0
      ? 'for i in {1..${30 + random.nextInt(30)}}; do echo "line \$i"; done; '
      : '';
  String say(String text) =>
      'printf %s ${base64.encode(utf8.encode(text))} | base64 -d; ';
  final end = switch (random.nextInt(6)) {
    0 => 'exit ${random.nextInt(4)}',
    1 => r'echo "$PYTEST_ADDOPTS|$PYTHONPATH"; echo words >&2; exit 5',
    2 => 'exit 124',
    _ => 'sleep 9 & wait',
  };
  final trap = random.nextBool() ? "trap '${say(last)}exit 1' TERM; " : '';
  return (
    script: '$trap$many${say(first)}$end',
    options: random.nextInt(5) == 0 ? ['-t', '2'] : ['-t', '1'],
    about: jsonEncode([first, if (trap.isNotEmpty) last, many, end]),
  );
}

/// What fit.sh did, its stdout and stderr in one.
Future<(int, String)> _run(
  List<String> words, {
  required bool python,
  Map<String, String> environment = const {},
}) async {
  final done = await Process.run(
    'bash',
    ['-c', r'exec "$@" 2>&1', 'fit', _fit, ...words],
    environment: {
      'GITHUB_ACTIONS': '',
      'GATE_CAP_END': '',
      'PYTEST_ADDOPTS': '',
      'PYTHONPATH': '',
      'UTILS_GATE': python ? 'python' : 'dart',
      ...environment,
    },
    stdoutEncoding: latin1,
  );
  return (done.exitCode, done.stdout as String);
}

void main() {
  setUpAll(() async {
    // Compiles the program, so that no case waits for it.
    final ready = await Process.run('$_utils/scripts/dart_gate.sh', [
      'gate_cap_dart',
      'fit',
    ]);
    expect(ready.exitCode, 2, reason: '${ready.stderr}');
  });

  test('the same words and codes for random output', () async {
    final random = Random(_seed);
    final cases = [for (var i = 0; i < _rounds; i++) _case(random)];
    final codes = <int, int>{};
    for (var at = 0; at < cases.length; at += _side) {
      await Future.wait([
        for (final one in cases.skip(at).take(_side))
          () async {
            final words = [...one.options, '--', 'bash', '-c', one.script];
            final (shell, dart) = await (
              _run(words, python: true),
              _run(words, python: false),
            ).wait;
            expect(dart, shell, reason: 'SEED=$_seed ${one.about}');
            codes.update(shell.$1, (n) => n + 1, ifAbsent: () => 1);
          }(),
      ]);
    }
    printOnFailure('$codes');
    expect(codes.keys, containsAll([0, 1]));
  });

  final soon = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 1;
  final cases = <String, (List<String>, Map<String, String>)>{
    'no command': (['--'], {}),
    'no words': ([], {}),
    'no dashes': (['true'], {}),
    'a limit of two digits': (['-t', '60', '--', 'true'], {}),
    'a limit over the ceiling': (['-t', '9', '--', 'true'], {}),
    'a command that is not there': (['--', 'no-such-command', 'a'], {}),
    'no time left': (['--', 'false'], {'GATE_CAP_END': '$soon'}),
    'a broken end': (['--', 'false'], {'GATE_CAP_END': 'soon'}),
    'CI': (['-t', '1', '--', 'sleep', '1.5'], {'GITHUB_ACTIONS': 'true'}),
    'CI, not there': (['--', 'no-such-command'], {'GITHUB_ACTIONS': 'true'}),
    'pytest options are kept': (
      ['-t', '4', '--', 'env'],
      {'PYTEST_ADDOPTS': '-q', 'PYTHONPATH': '/a:/b'},
    ),
  };
  for (final MapEntry(:key, value: (words, env)) in cases.entries) {
    test(key, () async {
      // `env` also shows what the two launch ways differ in on purpose.
      String same(String text) => LineSplitter.split(text)
          .where((l) => !words.contains('env') || l.startsWith('PYT'))
          .map((l) => l.replaceFirst(RegExp('^.*line [0-9]+: '), ''))
          .join('\n');
      final shell = await _run(words, python: true, environment: env);
      final dart = await _run(words, python: false, environment: env);
      expect(dart.$1, shell.$1);
      expect(same(dart.$2), same(shell.$2));
    });
  }

  test('stdin reaches the command', () async {
    for (final way in ['python', 'dart']) {
      final done = await Process.run('bash', [
        '-c',
        'echo hello | UTILS_GATE=$way "$_fit" -- cat',
      ]);
      expect((done.exitCode, done.stdout), (0, 'hello\n'), reason: way);
    }
  });

  test('a stopped run ends its command and leaves no log', () async {
    final folder = Directory.systemTemp.createTempSync('fit_test.');
    addTearDown(() => folder.deleteSync(recursive: true));
    final script =
        'touch ${folder.path}/up; '
        'trap "touch ${folder.path}/down; exit" TERM; sleep 9 & wait';
    final run = await Process.start(
      _fit,
      ['--', 'bash', '-c', script],
      environment: {
        'UTILS_GATE': 'dart',
        'GITHUB_ACTIONS': '',
        'GATE_CAP_END': '',
        'TMPDIR': folder.path,
      },
    );
    final up = File('${folder.path}/up');
    while (!up.existsSync()) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    // The launcher waits for the program, as gate_cap.sh stops the whole tree:
    // here the program itself gets the signal.
    await Process.run('pkill', ['-TERM', '-P', '${run.pid}']);
    expect(await run.exitCode, 143);
    expect(
      folder.listSync().map((f) => f.path.split('/').last),
      unorderedEquals(['up', 'down']),
    );
  });

  test('the shell tests of fit.sh pass both ways', () async {
    for (final way in ['python', 'dart']) {
      final done = await Process.run(
        '$_utils/gate_cap/tests/test_fit.sh',
        [],
        environment: {'UTILS_GATE': way},
      );
      expect(done.exitCode, 0, reason: '$way: ${done.stdout}');
    }
  });
}
