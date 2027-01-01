/// Runs the compiled checks and their shell twins on the same random files:
/// the same words on both streams and the same exit code.
@TestOn('linux')
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';

/// `SEED=n` gives other random cases.
final Random _random = Random(int.parse(Platform.environment['SEED'] ?? '3'));

/// `TWIN_CASES=n` gives more of them.
final int _cases = int.parse(Platform.environment['TWIN_CASES'] ?? '150');

final String _home = Directory.current.parent.path;

T _pick<T>(List<T> items) => items[_random.nextInt(items.length)];
bool _maybe(double chance) => _random.nextDouble() < chance;
List<T> _some<T>(int most, T Function() make) =>
    List.generate(_random.nextInt(most + 1), (_) => make());

void main() {
  late Directory temp;
  late Directory work;
  var seen = <int, int>{};

  setUpAll(() => temp = Directory.systemTemp.createTempSync('gate_checks'));
  tearDownAll(() => temp.deleteSync(recursive: true));
  setUp(() {
    work = Directory('${temp.path}/work')..createSync();
    seen = {};
  });
  tearDown(() => work.deleteSync(recursive: true));

  void write(String path, String text) => File('${work.path}/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void clear() => work
    ..deleteSync(recursive: true)
    ..createSync();

  void compile(String check) {
    final done = Process.runSync('dart', [
      'compile', 'exe', 'bin/$check.dart', '-o', '${temp.path}/$check', //
    ]);
    expect(done.exitCode, 0, reason: '${done.stdout}${done.stderr}');
  }

  void same(String check, List<String> args, String Function() situation) {
    final ours = Process.runSync(
      '${temp.path}/$check',
      args,
      workingDirectory: work.path,
      environment: {'UTILS_HOME': _home},
    );
    final theirs = Process.runSync(
      'bash',
      ['$_home/scripts/$check.sh', ...args],
      workingDirectory: work.path,
      environment: {'UTILS_GATE': 'python'},
    );
    expect(
      '${ours.exitCode}\n${ours.stdout}\n${ours.stderr}',
      '${theirs.exitCode}\n${theirs.stdout}\n${theirs.stderr}',
      reason: '$check $args\n${situation()}',
    );
    seen.update(ours.exitCode, (n) => n + 1, ifAbsent: () => 1);
  }

  test('check_no_binaries', () {
    compile('check_no_binaries');
    String name() {
      final stem = _some(3, () => _pick(r'''ab1[]!^-\ '"$*?ż.'''.split('')));
      final ending = _pick([
        '.png', '.PNG', '.db', '.sqlite3-wal', '.txt', 'png', '.a', '.pngx',
        '.tar.gz', '', //
      ]);
      final dir = _pick(['', '', 'd/', 'd/e f/']);
      return '${dir}x${stem.join()}$ending';
    }

    for (var i = 0; i < _cases; i++) {
      clear();
      final files = {for (var n = 0; n < 8; n++) name()}.toList();
      for (final file in files) {
        write(file, 'x');
      }
      void git(List<String> args) =>
          Process.runSync('git', args, workingDirectory: work.path);
      git(['init', '-q']);
      final added = files.where((_) => _maybe(0.9)).toList();
      if (added.isNotEmpty) git(['--literal-pathspecs', 'add', '--', ...added]);
      String glob() => _maybe(0.3)
          ? _pick(files)
          : _some(
              5,
              () => _pick([
                '*', '*', '?', 'x', 'a', 'd/', '.png', '.db', '[a-c1]', '[!a]',
                '[^b-]', '[]a]', '[b-a]', '[[:alpha:]]', '[![:digit:]]', '[', //
                ']', r'\*', r'\[', r'\', 'ż', ' ', '[a', r'[\]]', '-', //
              ]),
            ).join();
      if (_maybe(0.8)) {
        final lines = [
          ..._some(4, glob),
          ..._some(1, () => _pick(['# *', '  #x', '', '   '])),
        ]..shuffle(_random);
        write(
          '.binary-allowlist',
          lines.join('\n') + (_maybe(0.5) ? '\n' : ''),
        );
      }
      same('check_no_binaries', files, () {
        final list = File('${work.path}/.binary-allowlist');
        return list.existsSync() ? list.readAsStringSync() : '(no list)';
      });
    }
    expect(seen.keys, containsAll([0, 1]));
  });

  test('check_no_crdt_sync_override', () {
    compile('check_no_crdt_sync_override');
    String line() {
      final indent = _pick(['', '', '  ', '  ', '    ', '    ', '\t', '   ']);
      final key = _pick([
        'dependency_overrides:', 'dependency_overrides:', 'dependencies:',
        'crdt_sync:', 'crdt_sync:', 'sync_settings_ui:', 'path: ../x',
        'path: ../x',
        'git: y',
        '# note',
        '',
        'my_crdt_sync:',
        'crdt_sync: 1', //
      ]);
      return '$indent$key${_pick(['', '', '', ' ', '\r'])}';
    }

    for (var i = 0; i < _cases; i++) {
      clear();
      for (final file in ['pubspec.yaml', 'b.yaml']) {
        if (_maybe(0.2)) continue;
        final text = [
          if (_maybe(0.6)) 'dependency_overrides:',
          ..._some(9, line),
        ].join('\n');
        write(file, _maybe(0.5) ? text : '$text\n');
      }
      final args = [
        ..._some(
          2,
          () => [
            '-p',
            _pick(['crdt_sync', 'my_crdt_sync']),
          ],
        ),
        if (_maybe(0.5)) ['pubspec.yaml', 'b.yaml', 'gone.yaml'],
        if (_maybe(0.05)) ['--help'],
      ].expand((part) => part).toList();
      same('check_no_crdt_sync_override', args, () {
        final pubspec = File('${work.path}/pubspec.yaml');
        return pubspec.existsSync() ? pubspec.readAsStringSync() : '(gone)';
      });
    }
    expect(seen.keys, containsAll([0, 1]));
  });

  test('check_no_gms_signin', () {
    compile('check_no_gms_signin');
    String lockLine() => _pick([
      'packages:', 'sdks:', '  google_sign_in:', '  google_sign_in_android:',
      '  google_sign_in_web:', '  google_sign_in_platform_interface: ',
      '    google_sign_in_ios:', '  google_sign_in_ios: x', '  yaml:',
      '  google_identity_services_web:', '', //
    ]);
    String gradleLine() {
      final name = _pick([
        'play-services-auth', 'play-services-identity-credentials', 'googleid',
        'play-services-auth-api-phone', 'credentials-play-services-auth',
        'play-services-authż', //
      ]);
      return _pick(['', '', '  ', '// ', ' * ', '# ', '/* ']) +
          _pick([
            'implementation("com.google.android.gms:$name:21.0.0")',
            "implementation 'com.google.android.gms:$name'",
            'com.google.android.gms:$name',
            'x = { group = "g", name = "$name" }',
            'name="$name"',
            'com.google.android.libraries.identity.googleid:googleid:1',
            'androidx.credentials:credentials-play-services-auth:1',
            'id("com.google.gms.google-services")',
          ]);
    }

    for (var i = 0; i < _cases; i++) {
      clear();
      for (final dir in ['', 'app/', 'app/build/', 'b c/', '.claude/w/']) {
        if (_maybe(0.4)) continue;
        write(
          '${dir}pubspec.lock',
          ['packages:', ..._some(5, lockLine)].join('\n'),
        );
        for (final file in [
          'build.gradle', 'app/build.gradle.kts', 'gradle/x.versions.toml',
          'build/build.gradle', 'settings.gradle', //
        ]) {
          if (_maybe(0.8)) continue;
          write(
            '${dir}android/$file',
            [gradleLine(), ..._some(2, gradleLine)].join('\n'),
          );
        }
      }
      if (Directory('${work.path}/app').existsSync() && _maybe(0.3)) {
        Link('${work.path}/linked').createSync('app');
      }
      final args = _pick([
        <String>[], ['.'], ['./'], ['app'], ['app/', 'b c'], ['linked'],
        ['app/build'], ['app/pubspec.lock'], ['pubspec.lock', 'gone'],
        [work.path], ['--apk'], ['--apk', 'gone.apk'], ['-h'], //
      ]);
      same('check_no_gms_signin', args, () {
        final files = Process.runSync('grep', [
          '-r', '', '.', //
        ], workingDirectory: work.path);
        return '${files.stdout}';
      });
    }
    expect(seen.keys, containsAll([0, 1, 2]));
  });

  test('check_no_gms_signin --apk', () {
    compile('check_no_gms_signin');
    const credentials = 'androidx.credentials_credentials-play-services-auth';
    final entries = [
      'googleid.properties', 'play-services-auth.properties',
      'play-services-fido.properties', 'res/googleid.properties',
      'META-INF/$credentials.version', //
    ];
    for (var i = 0; i < 20; i++) {
      clear();
      final files = {'classes.dex', ..._some(3, () => _pick(entries))};
      for (final file in files) {
        write(file, 'x');
      }
      Process.runSync('zip', [
        '-q', 'a b.apk', ...files, //
      ], workingDirectory: work.path);
      same('check_no_gms_signin', ['--apk', 'a b.apk'], files.toString);
    }
    write('no.apk', 'this is no archive');
    same('check_no_gms_signin', ['--apk', 'no.apk'], () => 'no archive');
    expect(seen.keys, containsAll([0, 1]));
  });

  test('check_subproject_scope', () {
    compile('check_subproject_scope');
    for (final args in [
      for (final dir in Directory(_home).listSync().whereType<Directory>())
        [dir.uri.pathSegments[dir.uri.pathSegments.length - 2]],
      ['gone'],
      <String>[],
      ['a', 'b'],
    ]) {
      same('check_subproject_scope', args, () => '');
    }
    expect(seen.keys, containsAll([0, 1]));
  });
}
