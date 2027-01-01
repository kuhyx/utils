/// Runs the compiled scripts and their shell twins in the same random
/// checkout, with programs that only note how they were called: the same
/// calls, words and exit codes.
@TestOn('linux')
@Timeout(Duration(minutes: 15))
library;

import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';
import 'package:utils_scripts/utils_scripts.dart';

/// `SEED=n` gives other random cases.
final Random _random = Random(int.parse(Platform.environment['SEED'] ?? '7'));

/// `TWIN_CASES=n` gives more of them.
final int _cases = int.parse(Platform.environment['TWIN_CASES'] ?? '40');

final String _home = Directory.current.parent.path;

/// Notes the call and, by chance, fails: the same call ends the same way.
const String _stub = r'''
#!/bin/bash
name="$(basename "$0")"
if [[ "$name" == python3 && "$1" == -c ]]; then exec /usr/bin/python3 "$@"; fi
echo "$name $* | $PWD | ${PYTHONPATH:-} ${CHROME_EXECUTABLE:-}" >>"$LOG"
echo "out of $name"
echo "err of $name" >&2
if [[ "$name" == xvfb-run ]]; then shift 3; exec "$@"; fi
sum="$(cksum <<<"$* $SALT")"
((${sum%% *} % 5)) || exit 3
''';

/// Firebase with its state in a folder: a file per app, with its id and the
/// fingerprints that it has.
const String _firebase = r'''
#!/bin/bash
echo "firebase $*" >>"$LOG"
cd "$STATE"
case "$1" in
    login:list) cat login ;;
    apps:list)
        [[ ! -e broken ]] || { echo '{"status":"error"}'; exit 1; }
        [[ ! -e odd ]] || { echo 'not json'; exit 0; }
        sep=""
        echo '{"status": "success", "result": ['
        for app in *.app; do
            [[ -e "$app" ]] || continue
            echo "$sep{\"packageName\": \"${app%.app}\", \"appId\": \"$(head -n 1 "$app")\"}"
            sep=,
        done
        echo ']}' ;;
    apps:create)
        echo "made $3"
        [[ ! -e full ]] || exit 4
        echo "1:$3" >"$5.app" ;;
    apps:android:sha:list)
        echo '{"result": ['
        cat -- $(grep -lx -- "$2" *.app)
        echo ']}' ;;
    apps:android:sha:create)
        echo "sha"
        [[ ! -e nosha ]] || exit 5
        echo "$3" | tr -d : | tr A-Z a-z >>"$(grep -lx -- "$2" *.app)" ;;
esac
''';

/// The version that the shell twin finds for a library.
const String _newest = r'''
source <(sed -n '/^manifest_version()/,/^}/p; /^newest_version()/,/^}/p' "$0")
for manifest in pyproject.toml pubspec.yaml addons/dev_tools/dev_tools.cfg package.json; do
    [[ ! -f "$UTILS_DIR/$1/$manifest" ]] || break
done
newest_version "$1" "$UTILS_DIR/$1/$manifest"
''';

/// Each shell has its own words for a program that it cannot start.
String _plain(String errors) => errors
    .split('\n')
    .where((line) => !RegExp(r': line \d+: |^cannot run ').hasMatch(line))
    .join('\n');

T _pick<T>(List<T> items) => items[_random.nextInt(items.length)];
bool _maybe(double chance) => _random.nextDouble() < chance;
List<T> _some<T>(int most, T Function() make) =>
    List.generate(_random.nextInt(most + 1), (_) => make());

void main() {
  late Directory temp;
  late Directory root;
  var codes = <int>{};

  void write(String path, String text, {bool runs = false}) {
    final file = File('${temp.path}/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    if (runs) Process.runSync('chmod', ['+x', file.path]);
  }

  Map<String, String> environment(String copy) => {
    'PATH': '${temp.path}/stubs:${Platform.environment['PATH']}',
    'HOME': '${temp.path}/home',
    'GIT_CONFIG_GLOBAL': '/dev/null',
    for (final who in ['AUTHOR', 'COMMITTER']) ...{
      'GIT_${who}_NAME': 't',
      'GIT_${who}_EMAIL': 't@example.invalid',
    },
    'PYTHONPATH': '',
    'CHROME_EXECUTABLE': '',
    'LOG': '${temp.path}/log',
    'SALT': '$_salt',
    'STATE': '${temp.path}/$copy',
    'UTILS_HOME': root.path,
  };

  void git(List<String> args) {
    final done = Process.runSync(
      'git',
      args,
      workingDirectory: root.path,
      environment: environment('a'),
    );
    expect(done.exitCode, 0, reason: '$args ${done.stderr}');
  }

  void commit() {
    git(['add', '-A']);
    git(['commit', '-q', '--allow-empty', '-m', 'c']);
  }

  setUpAll(() {
    temp = Directory.systemTemp.createTempSync('utils_scripts');
    root = Directory('${temp.path}/utils');
    for (final file in Directory('bin').listSync()) {
      final name = file.uri.pathSegments.last.split('.').first;
      final done = Process.runSync('dart', [
        'compile', 'exe', file.path, '-o', '${temp.path}/exe-$name', //
      ]);
      expect(done.exitCode, 0, reason: '${done.stdout}${done.stderr}');
    }
  });
  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() => codes = {});

  void clear(List<String> stubs) {
    for (final name in ['utils', 'stubs', 'home', 'a', 'b']) {
      final folder = Directory('${temp.path}/$name');
      if (folder.existsSync()) folder.deleteSync(recursive: true);
      folder.createSync();
    }
    _salt = _random.nextInt(1000);
    for (final name in stubs) {
      write('stubs/$name', _stub, runs: true);
    }
    for (final name in [
      'deploy', 'provision_firebase_android', 'run_subproject_tests', //
      'test_all', 'test_changed',
    ]) {
      write(
        'utils/scripts/$name.sh',
        File('$_home/scripts/$name.sh').readAsStringSync(),
        runs: true,
      );
    }
    // No gate, so each launcher goes on to its shell code.
    write('utils/scripts/dart_gate.sh', '#!/bin/sh\nexit 125\n', runs: true);
    git(['init', '-q', '-b', 'main']);
  }

  void same(String script, List<String> args, String situation) {
    final log = File('${temp.path}/log');
    String outcome(String copy, String program, List<String> args) {
      log.writeAsStringSync('');
      final done = Process.runSync(
        program,
        args,
        workingDirectory: root.path,
        environment: environment(copy),
      );
      codes.add(done.exitCode);
      return '${done.exitCode}\n-- out\n${done.stdout}\n-- err\n'
          '${_plain(done.stderr as String)}\n-- calls\n'
          '${log.readAsStringSync()}';
    }

    final ours = outcome('a', '${temp.path}/exe-$script', args);
    final theirs = outcome('b', 'bash', [
      '${root.path}/scripts/$script.sh', ...args, //
    ]);
    expect(ours, theirs, reason: '$script $args\n$situation');
  }

  test('compareVersions is sort -V', () {
    String version() => _some(
      9,
      () => _pick([
        '0', '1', '2', '10', '01', '.', '.', '.', '-', '+', '~', 'a', 'rc', //
        '.b', 'Z', '_',
      ]),
    ).join();
    for (var i = 0; i < _cases * 10; i++) {
      final versions = [for (var n = 0; n < 6; n++) 'v${version()}'];
      write('versions', '${versions.join('\n')}\n');
      final sorted = Process.runSync(
        'sort',
        ['-V', '${temp.path}/versions'],
        environment: {'LC_ALL': 'C'},
      );
      expect(
        ([...versions]..sort(compareVersions)).join('\n'),
        (sorted.stdout as String).trimRight(),
      );
    }
  });

  test('run_subproject_tests', () {
    for (var i = 0; i < _cases; i++) {
      clear(['uv']);
      final extras = _pick([
        '', '[project.optional-dependencies]\n', //
        '[project.optional-dependencies]\nz = []\ndev = ["x"]\n"a b" = []\n',
      ]);
      write('utils/p/pyproject.toml', '[project]\nname = "p"\n$extras');
      same(
        'run_subproject_tests',
        _pick([
          ['p'], ['p', '-q', 'a b'], ['p', ''], ['gone'], [], //
        ]),
        extras,
      );
    }
    expect(codes, containsAll([0, 1, 3]));
  });

  /// A folder that may be a package of any kind, or of several.
  void package(String name) {
    // In one piece it would make this file a test for a browser.
    const testOn = '@TestOn';
    for (final (file, text) in [
      ('pyproject.toml', '[project]\n'),
      ('pubspec.yaml', _maybe(0.5) ? 'name: x\n' : '    sdk: flutter\n'),
      ('package.json', '{}\n'),
      ('tests/test_x.py', ''),
      ('tests/conftest.py', ''),
      ('tests/sub/test_y.py', ''),
      ('example/pubspec.yaml', ''),
      ('sub/pubspec.yaml', ''),
      ('test/a_test.dart', ''),
      ('test/b_test.dart', "$testOn('browser')\n"),
      ('x.dart', ''),
    ]) {
      if (_maybe(0.3)) write('utils/$name/$file', text);
    }
    if (_maybe(0.2)) {
      write(
        'utils/$name/test.sh',
        '#!/bin/sh\necho own\nexit ${_random.nextInt(2)}\n',
        runs: _maybe(0.8),
      );
    }
  }

  const names = [
    'agent_ready', 'B', 'a_b', 'ab', 'repo_contract', 'scripts', 'ż', 'c d', //
  ];

  test('test_all', () {
    for (var i = 0; i < _cases; i++) {
      clear(['uv', 'dart', 'flutter', 'pnpm', 'python3', 'xvfb-run']);
      write('utils/scripts/check_md_naming.sh', _stub, runs: true);
      if (_maybe(0.8)) write('utils/kuhy_credit/flutter/example/x', '');
      names.where((_) => _maybe(0.5)).forEach(package);
      commit();
      final files = Process.runSync('find', [root.path, '-type', 'f']);
      final args = _pick([
        <String>[], <String>[], ['--list'], ['generated'], ['credit_pages'], //
        ['ab', 'gone', ''], ['a_b', '--list'],
      ]);
      same('test_all', args, '${files.stdout}');
    }
    expect(codes, containsAll([0, 1]));
  });

  test('test_changed', () {
    for (var i = 0; i < _cases * 3; i++) {
      clear(['uv', 'python3']);
      names.where((_) => _maybe(0.5)).forEach(package);
      commit();
      final did = <String>[];
      for (final _ in _some(4, () => 0)) {
        final file =
            '${_pick(['', '${_pick(names)}/', '${_pick(names)}/d/'])}'
            '${_pick(['new', 'x y', 'old'])}'
            '${_pick(['.py', '.sh', '.md', '.dart', '.yaml', '.json', ''])}';
        did.add(file);
        write('utils/$file', '$i');
        switch (_random.nextInt(4)) {
          case 0:
            git(['add', '--', file]);
          case 1:
            commit();
            File('${root.path}/$file').writeAsStringSync('again');
          case 2:
            commit();
            File('${root.path}/$file').deleteSync();
            did.add('deleted');
        }
      }
      same('test_changed', [], '$did');
    }
    expect(codes, containsAll([0, 3]));
  });

  test('deploy', () {
    final pins = RegExp(
      r'^ {4}check_tag (\S+) (\S+)$',
      multiLine: true,
    ).allMatches(File('$_home/scripts/deploy.sh').readAsStringSync());
    expect(pins.length, greaterThan(20));
    for (var i = 0; i < _cases ~/ 8; i++) {
      clear([]);
      write(
        'stubs/systemctl',
        '#!/bin/sh\nexit ${_maybe(0.8) ? 0 : 3}\n',
        runs: true,
      );
      String version() => '0.${_random.nextInt(3)}.${_pick([1, 2, 9, 10])}';
      for (final pin in pins) {
        final folder = 'utils/${pin.group(2)}';
        final own = version();
        final (file, text) = _pick([
          ('pyproject.toml', '[project]\nversion = "$own"\n'),
          ('pubspec.yaml', 'name: x\nversion: $own\nversion: 9\n'),
          ('addons/dev_tools/dev_tools.cfg', 'version = "$own",\n'),
          ('package.json', '{\n  "version": "$own",\n}\n'),
        ]);
        write('$folder/$file', text);
        write('$folder/code', '1');
        if (_maybe(0.2)) {
          write('$folder/flutter/pubspec.yaml', 'version: ${version()}\n');
        }
        if (_maybe(0.2)) {
          write('$folder/web/package.json', '  "version": "${version()}"\n');
        }
        if (_maybe(0.1)) write('$folder/pyproject.toml', 'no version\n');
      }
      for (final name in ['sickdays', 'app_errors']) {
        write(
          'utils/$name/install.sh',
          '#!/bin/sh\necho install $name\nexit ${_maybe(0.2) ? 6 : 0}\n',
          runs: true,
        );
      }
      commit();
      final healthy = _maybe(0.5);
      for (final pin in pins) {
        final exact = Process.runSync(
          'bash',
          [
            '-c', _newest, '$_home/scripts/deploy.sh', pin.group(2)!, //
          ],
          environment: {'UTILS_DIR': root.path},
        ).stdout.toString().trim();
        final tag = healthy || _maybe(0.8) ? exact : version();
        git(['tag', '-f', '${pin.group(1)}-v$tag']);
      }
      git(['init', '-q', '--bare', '${temp.path}/a/origin']);
      git(['remote', 'add', 'origin', '${temp.path}/a/origin']);
      git(['push', '-q', '--tags', 'origin', 'main']);
      if (!healthy) {
        for (final pin in pins.where((_) => _maybe(0.3))) {
          write(
            'utils/${pin.group(2)}/${_pick([
              'README.md', 'uv.lock', 'code', 'test/x', 'src/a.test.ts', //
              'latest/x', 'new', 'd/uv.lock',
            ])}',
            'later',
          );
        }
      }
      commit();
      const share = 'home/.local/share';
      for (final (app, package) in [
        ('sickdays', 'sickdays'),
        ('app-errors', 'app_errors'),
      ]) {
        if (!healthy && _maybe(0.3)) continue;
        final module = healthy || _maybe(0.6)
            ? '${root.path}/$package/$package/__init__.py'
            : '/elsewhere/__init__.py';
        write(
          '$share/$app/venv/bin/python',
          '#!/bin/sh\necho $module\n',
          runs: true,
        );
      }
      if (!healthy && _maybe(0.3)) {
        write('utils/sickdays/sickdays/gui/_text.py', '');
      }
      if (healthy || _maybe(0.7)) {
        write('$share/sickdays/venv/bin/sickdays', '');
      }
      Directory('${temp.path}/home/.local/bin').createSync(recursive: true);
      if (healthy || _maybe(0.7)) {
        Link('${temp.path}/home/.local/bin/sickdays').createSync(
          healthy || _maybe(0.7)
              ? '${temp.path}/$share/sickdays/venv/bin/sickdays'
              : '/elsewhere',
        );
      }
      for (final args in [
        ['--verify-only'],
        <String>[],
        _pick([
          ['--help'], ['--verify-only', '-h'], ['-x', '-h'], ['--list'], //
        ]),
      ]) {
        same('deploy', args, 'case $i');
      }
    }
    expect(codes, containsAll([0, 1]));
  });

  test('provision_firebase_android', () {
    for (var i = 0; i < _cases * 2; i++) {
      clear([]);
      write('stubs/firebase', _firebase, runs: true);
      const sha = r'printf "\t SHA1: AB:0%s\n\t SHA1: 2\n" "${#4}"';
      write(
        'stubs/keytool',
        '#!/bin/sh\necho "keytool \$*" >>"\$LOG"\n'
            'echo "Alias"\n'
            '${_maybe(0.9) ? sha : 'exit 1'}\n',
        runs: true,
      );
      if (_maybe(0.95)) write('home/.android/debug.keystore', '');
      if (_maybe(0.95)) write('home/.android/release/kuhy-release.jks', '');
      if (_maybe(0.95)) {
        write(
          'home/src/home_inventory/android/key.properties',
          'storePassword=a=b c\nkeyPassword=x\nkeyAlias=up\n#keyAlias=no\n',
        );
      }
      final did = <String>[];
      for (final copy in ['a', 'b']) {
        write('$copy/login', 'Logged in as x\n');
      }
      void both(String file, String text) {
        did.add('$file $text');
        write('a/$file', text);
        write('b/$file', text);
      }

      if (_maybe(0.1)) both('login', 'No account\n');
      for (final what in ['broken', 'odd', 'full', 'nosha']) {
        if (_maybe(0.12)) both(what, '');
      }
      for (final app in [
        'dev.kuhy.todo', 'com.kuhy.workout_app', 'com.kuhy.diet_guard_app', //
        'com.kuhy.home_inventory', 'com.kuhy.wake_alarm_sync', 'other',
      ]) {
        if (_maybe(0.5)) {
          both(
            '$app.app',
            '1:$app\n${_pick(['', 'ab028\n', 'ab038\nab028\n'])}',
          );
        }
      }
      same(
        'provision_firebase_android',
        _pick([
          [], [], [], ['--dry-run'], ['--dry-run'], ['-h'], ['x'], //
          ['--dry-run', '--help'],
        ]),
        '$did',
      );
    }
    expect(codes, containsAll([0, 1, 5]));
  });
}

int _salt = 0;
