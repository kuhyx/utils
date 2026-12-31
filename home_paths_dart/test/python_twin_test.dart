/// Runs the Python twin on the same files, for as long as it exists.
@TestOn('linux')
library;

import 'dart:io';
import 'dart:math';

import 'package:home_paths/home_paths.dart';
import 'package:test/test.dart';

const List<String> bits = [
  'Path.home()', '.joinpath(', 'os.environ', '.get', "['HOME']", '("HOME")', //
  'expanduser(', '~/', 'p.join(', 'filepath.Join(', 'join(', 'homedir()',
  'home', 'HOME', 'homeDir', r'$', '{', '}', '/', '"', "'", '`', ' / ', ', ',
  ',', '+', ' ', '\u00a0', '\x1c', '\ufeff', 'é', 'ż', 'todo', 'src', 'x',
  'my-app', 'a.b', '.', '.config', 'Library', '#', '//', '*', '--',
  'home-paths: allow', '\n', '\r', '\r\n', '\x0b', '\u2028', '_', '9', ')',
];

const List<String> whole = [
  'Path.home() / "', 'Path.home().joinpath("', "os.environ['HOME'], '", //
  "os.environ.get('HOME') + '/", 'expanduser("~/', "p.join(home, '",
  "path.join(os.homedir(), '", r'"$home/', r'"${HOME}/', 'f"{home}/',
];

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('home_twin'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void same(List<String> args) {
    final python = Process.runSync(
      'python3',
      ['home_paths/check.py', ...args],
      workingDirectory: '..',
      environment: {'PYTHONPATH': '.'},
    );
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = runHomePaths(args, out: out, err: err);
    expect(out.toString().split('\n'), python.stdout.toString().split('\n'));
    expect(err.toString(), python.stderr);
    expect(code, python.exitCode);
    expect('\n'.allMatches(out.toString()).length, greaterThan(1000));
  }

  test('4000 random files give the same report', () {
    final random = Random(9);
    String one(List<String> from) => from[random.nextInt(from.length)];
    const names = ['a.py', 'B.dart', 'é.sh', 'test_a.py', 'c_test.go', 'd.md'];
    const dirs = ['', 'pkg/', 'pkg-x/', 'pkg/sub/', 'build/', 'tests/', '.h/'];
    for (var i = 0; i < 4000; i++) {
      final text = StringBuffer();
      for (var n = random.nextInt(12); n > 0; n--) {
        if (random.nextBool()) {
          text.write('${one(whole)}${one(bits)}${one(bits)}');
        } else {
          text.write(one(bits));
        }
        if (random.nextInt(3) == 0) text.write('\n');
      }
      File('${tmp.path}/${one(dirs)}$i${one(names)}')
        ..createSync(recursive: true)
        ..writeAsStringSync(text.toString());
    }
    Link('${tmp.path}/link.py').createSync('${tmp.path}/0a.py');
    Link('${tmp.path}/linked').createSync('${tmp.path}/pkg');
    same(['--all', tmp.path]);
    same([
      for (final file in tmp.listSync(recursive: true)) file.path,
      '${tmp.path}/./pkg//gone.py',
    ]);
  });
}
