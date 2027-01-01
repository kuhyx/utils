/// Runs the compiled gate and its shell twin on two copies of the same random
/// repo: the same words, exit codes and records after every command.
library;

import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';

/// `SEED=n` gives other random cases.
final int _seed = int.parse(Platform.environment['SEED'] ?? '5');
late Random _random;

/// `TWIN_CASES=n` gives more of them.
final int _cases = int.parse(Platform.environment['TWIN_CASES'] ?? '25');

final String _home = Directory.current.parent.path;

/// Stands in for pre-commit: a hook called `bad...` fails.
const String _preCommit = r'''
#!/bin/bash
echo "stub: $*"
[[ -z "${SPOIL:-}" ]] || echo spoilt >>f
case " $* " in *" bad"*) echo "it fails" >&2; exit 1 ;; esac
[[ "$4" != --all-files ]] || ! grep -q 'id: bad' .pre-commit-config.yaml
''';

const String _testChanged = r'''
#!/bin/bash
echo "tests since $TEST_CHANGED_BASE"
exit "$(cat code 2>/dev/null || echo 0)"
''';

T _pick<T>(List<T> items) => items[_random.nextInt(items.length)];
bool _maybe(double chance) => _random.nextDouble() < chance;
List<T> _some<T>(int most, T Function() make) =>
    List.generate(_random.nextInt(most + 1), (_) => make());

/// Into how many suites the cases go.
const int _parts = 2;

/// The tests of one [part]: `shell_twin_<part>_test.dart` share the cases out,
/// and run side by side.
void twinTests(int part) {
  _random = Random(_seed * _parts + part);
  late Directory temp;
  late String exe;
  late Map<String, String> environment;

  setUpAll(() {
    temp = Directory.systemTemp.createTempSync('gate_stamp');
    exe = '${temp.path}/gate_stamp';
    final done = Process.runSync('dart', [
      'compile', 'exe', 'bin/gate_stamp.dart', '-o', exe, //
    ]);
    expect(done.exitCode, 0, reason: '${done.stdout}${done.stderr}');
    Directory('${temp.path}/bin').createSync();
    File('${temp.path}/bin/pre-commit').writeAsStringSync(_preCommit);
    Process.runSync('chmod', ['+x', '${temp.path}/bin/pre-commit']);
    environment = {
      'PATH': '${temp.path}/bin:${Platform.environment['PATH']}',
      // `~` of .gate-inputs, and no git config of this machine.
      'HOME': temp.path,
      'GIT_CONFIG_GLOBAL': '/dev/null',
      'UTILS_HOME': _home,
      'UTILS_GATE': 'python',
      for (final who in ['AUTHOR', 'COMMITTER']) ...{
        'GIT_${who}_NAME': 't',
        'GIT_${who}_EMAIL': 't@example.invalid',
        'GIT_${who}_DATE': '2026-01-01T00:00:00Z',
      },
      for (final ref in ['FROM', 'TO']) 'PRE_COMMIT_${ref}_REF': '',
    };
  });
  tearDownAll(() => temp.deleteSync(recursive: true));

  String dir(String name) => '${temp.path}/$name';

  ProcessResult run(
    String where,
    String program,
    List<String> args, [
    Map<String, String> more = const {},
  ]) => Process.runSync(
    program,
    args,
    workingDirectory: dir(where),
    environment: {...environment, ...more},
  );

  void git(String where, List<String> args) {
    final done = run(where, 'git', args);
    expect(done.exitCode, 0, reason: '$args ${done.stderr}');
  }

  void write(String where, String path, String text) =>
      File('${dir(where)}/$path')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);

  void commit(String where) {
    git(where, ['add', '-A']);
    git(where, ['commit', '-q', '--allow-empty', '-m', 'c']);
  }

  /// Times and the name of the copy are the only differences allowed.
  String plain(String text, String copy) => text
      .replaceAll(dir(copy), '<repo>')
      .replaceAll(RegExp(r'\d{4}-\d\d-\d\dT[\d:+-]+'), '<time>')
      .replaceAll(RegExp(r' +\d+s\b'), ' <s>');

  String records(String copy) => [
    for (final name in ['gate-stamp', 'gate-steps', 'gate-green'])
      if (File('${dir(copy)}/.git/$name') case final file
          when file.existsSync())
        // Steps that run at once are recorded in any order.
        [
          name,
          ...(name == 'gate-stamp'
              ? file.readAsLinesSync()
              : (file.readAsLinesSync()..sort())),
        ].join('\n'),
  ].join('\n');

  /// Runs both, and gives the exit code.
  int same(
    List<String> args,
    String situation, {
    Map<String, String> more = const {},
  }) {
    final ours = run('a', exe, args, more);
    final theirs = run('b', 'bash', [
      '$_home/scripts/gate_stamp.sh', ...args, //
    ], more);
    String all(ProcessResult done, String copy) => plain(
      '${done.exitCode}\n${done.stdout}\n${done.stderr}\n${records(copy)}',
      copy,
    );
    expect(all(ours, 'a'), all(theirs, 'b'), reason: '$args $more\n$situation');
    return ours.exitCode;
  }

  void clear() {
    for (final name in ['a', 'b', 'ext']) {
      final folder = Directory(dir(name));
      if (folder.existsSync()) folder.deleteSync(recursive: true);
      folder.createSync();
      git(name, ['init', '-q', '-b', 'main']);
    }
  }

  String config(List<String> ids) => [
    'repos:',
    '  - repo: local',
    '    hooks:',
    for (final id in ids) '      - id: $id',
    '      - {id: later, stages: [pre-push]}',
    '',
  ].join('\n');

  const files = [
    'f', 'd/x', 'd/y z', 'ż/ó', 'LICENSE', 'd/LICENSE', 'COPYING.md', //
  ];

  test('commands in any order', () {
    final codes = <String, Set<int>>{};
    const wanted = {
      'check': [0, 1],
      'steps': [0, 1, 2],
      'step': [0, 1, 2],
      'full': [0, 1, 2],
      'write': [0, 1],
    };
    Set<String> missing() => {
      for (final MapEntry(key: command, value: all) in wanted.entries)
        if (!(codes[command]?.containsAll(all) ?? false)) command,
    };
    // A part has few cases: when they left out an exit code, more follow, with
    // only the commands that still owe one.
    final cases = _cases / _parts;
    for (var i = 0; i < cases || (missing().isNotEmpty && i < cases * 4); i++) {
      final only = i < cases ? null : missing();
      clear();
      final ids = [
        ..._some(3, () => 'h${_random.nextInt(4)}').toSet(),
        if (_maybe(0.3)) 'bad',
        'last',
      ]..shuffle(_random);
      String spec() => _pick([
        'f',
        'd',
        'd/',
        '*',
        ':(glob)**/x',
        'nowhere',
        'ż',
        '!f',
        '!d/',
        '!d', //
        '!d/x', '!ż', '!LICENSE', '~/ext', dir('ext'), '${dir('ext')}/sub', //
        '/nowhere', '!', //
      ]);
      String line() =>
          '${_pick([...ids, 'h'])}:${_pick([' ', '  ', '', '\t'])}'
          '${_some(4, spec).join(_pick([' ', '  ', '\t']))}';
      final inputs = _maybe(0.8) ? '${_some(5, line).join('\n')}\n' : null;
      write('ext', 'sub/e', 'e');
      write('ext', 'g', 'g');
      commit('ext');
      final changedTests = _maybe(0.4);
      for (final copy in ['a', 'b']) {
        write(copy, '.pre-commit-config.yaml', config(ids));
        if (inputs != null) write(copy, '.gate-inputs', inputs);
        if (changedTests) {
          write(copy, 'scripts/test_changed.sh', _testChanged);
          run(copy, 'chmod', ['+x', 'scripts/test_changed.sh']);
        }
        for (final file in files.take(4)) {
          write(copy, file, 'x');
        }
        commit(copy);
      }
      final did = <String>['ids $ids', 'inputs $inputs'];
      for (var n = 0; n < 14; n++) {
        final text = '${_random.nextInt(4)}\n';
        final file = _pick(files);
        switch (_random.nextInt(10)) {
          case 0 || 1:
            did.add('commit $file');
            for (final copy in ['a', 'b']) {
              write(copy, file, text);
              commit(copy);
            }
          case 2:
            did.add('ext');
            write('ext', _pick(['g', 'sub/e', 'sub/new']), text);
            if (_maybe(0.5)) commit('ext');
          case 3:
            did.add('dirty f');
            for (final copy in ['a', 'b']) {
              write(copy, 'f', 'dirty');
            }
        }
        final all = <List<String>>[
          ['check'], ['check'], ['write'], ['write', '--dirty-ok'], //
          ['full'], ['full', '--list'], ['full', 'x'], ['steps'], //
          ['steps', '-j', '2'], ['steps', '--jobs', '1'], ['steps', '-j'], //
          ['steps', '-j', '0'], ['step'], ['step', 'later'], ['x'], [''], [], //
          for (final id in ids) ...[
            ['step', id], ['step', id], //
          ],
        ];
        final args = _pick([
          for (final args in all)
            if (only?.contains(args.firstOrNull) ?? true) args,
        ]);
        final more = {
          if (args.firstOrNull == 'step' && _maybe(0.1)) 'SPOIL': '1',
          if (args.firstOrNull == 'check') ...{
            'PRE_COMMIT_TO_REF': _pick(['', '', 'HEAD', 'HEAD~1', 'gone']),
            'PRE_COMMIT_FROM_REF': _pick(['', '0' * 40, 'HEAD~2', 'gone']),
          },
        };
        did.add('$args $more');
        final code = same(args, did.join('\n'), more: more);
        codes.putIfAbsent(args.firstOrNull ?? '', () => {}).add(code);
        if (_maybe(0.7)) {
          for (final copy in ['a', 'b']) {
            git(copy, ['checkout', '-q', '--', '.']);
          }
        }
      }
    }
    printOnFailure('$codes');
    for (final MapEntry(key: command, value: codesOf) in wanted.entries) {
      expect(codes[command], containsAll(codesOf), reason: command);
    }
  });

  test('full --list', () {
    clear();
    var good = 0;
    String stages() => _pick([
      '[manual]', '[pre-push, manual]', '[pre-push]', 'manual', 'manually', //
      '[]', '', '~', '[1, manual]', '{manual: 1}', '"manual"', '0', '3', //
    ]);
    for (var i = 0; i < _cases * 8 / _parts; i++) {
      final text = StringBuffer();
      if (_maybe(0.6)) text.writeln('default_stages: ${stages()}');
      text.writeln(_pick(['repos:', 'repos:', 'repos:', 'repos: []', 'x: 1']));
      for (final _ in _some(3, () => 0)) {
        text.writeln('  - repo: r\n    hooks:${_maybe(0.1) ? ' []' : ''}');
        for (final _ in _some(4, () => 0)) {
          final id = _pick([
            'a', 'b', 'c', '1', '1.50', 'yes', '~', '""', '"ż"', '0x1f', //
          ]);
          text.writeln(_maybe(0.1) ? '      - name: n' : '      - id: $id');
          if (_maybe(0.6)) text.writeln('        stages: ${stages()}');
        }
      }
      for (final copy in ['a', 'b']) {
        write(copy, '.pre-commit-config.yaml', '$text');
      }
      final ours = run('a', exe, ['full', '--list']);
      final theirs = run('b', '/usr/bin/python3', [
        '$_home/scripts/gate_stamp_hooks.py', '.pre-commit-config.yaml', //
      ]);
      // A broken config has other words, as Python shows where it broke.
      expect(
        '${ours.exitCode == 0}\n${ours.stdout}',
        '${theirs.exitCode == 0}\n${theirs.stdout}',
        reason: '$text\n${ours.stderr}\n${theirs.stderr}',
      );
      if (ours.exitCode == 0) good++;
    }
    expect(good, inInclusiveRange(_cases ~/ _parts, _cases * 8 ~/ _parts - 1));
  });
}
