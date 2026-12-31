import 'dart:io';

import 'package:home_paths/home_paths.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

List<String> segments(String text, [String name = 'sample.py']) => [
  for (final finding in scanText(name, text)) finding.segment,
];

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('home_paths'));
  tearDown(() => tmp.deleteSync(recursive: true));

  String write(String name, String text) {
    final file = File('${tmp.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    return file.path;
  }

  test('the line that served a stale backlog for a day', () {
    expect(segments("?? p.join(home, 'todo', 'BACKLOG.md'),"), ['todo']);
    expect(segments("p.join(home, 'src', 'todo', 'BACKLOG.md')"), isEmpty);
  });

  test('every way to spell it', () {
    const cases = {
      'Path.home() / "kuhylog"': 'kuhylog',
      'Path.home().joinpath("kuhylog")': 'kuhylog',
      "os.path.join(os.environ['HOME'], 'utils')": 'utils',
      'expanduser("~/screen-locker")': 'screen-locker',
      'filepath.Join(home, "octoforge")': 'octoforge',
      "path.join(os.homedir(), 'signal-bot')": 'signal-bot',
      r'final dir = Directory("$home/todo");': 'todo',
      r'BACKUP="${HOME}/phone_backups"': 'phone_backups',
      'f"{home}/scanlation-eval"': 'scanlation-eval',
    };
    for (final MapEntry(key: line, value: segment) in cases.entries) {
      expect(segments(line), [segment], reason: line);
    }
  });

  test('what may be under ~, dotfiles and other systems pass', () {
    for (final name in ['src', 'data', 'Downloads', 'Library', '.config']) {
      expect(segments('Path.home() / "$name" / "thing"'), isEmpty);
    }
  });

  test('comments, placeholders and the marker pass', () {
    expect(
      segments(r'# the shared gate in $HOME/utils, which owns it'),
      isEmpty,
    );
    expect(segments(r'  // see ${HOME}/todo for the note format'), isEmpty);
    expect(segments(r'"""One regex covers ``$HOME/x``."""'), isEmpty);
    expect(segments('x = f"{home}/todo"  # $allowMarker: a note'), isEmpty);
  });

  test('trees of others, tests and unreadable files give nothing', () {
    const bad = "p.join(home, 'todo', 'x')";
    for (final name in [
      'mcp-servers/a.py',
      'vendor/b.py',
      'skills/synced/x/scripts/f.py',
      'repo/tests/c.py',
      'repo/test_d.py',
      'repo/e_test.py',
      'notes.md',
    ]) {
      expect(scanFile(write(name, bad)), isEmpty, reason: name);
    }
    expect(scanFile('${tmp.path}/missing.py'), isEmpty);
    final blob = write('blob.py', '');
    File(blob).writeAsBytesSync([0xff, 0xfe, ...bad.codeUnits]);
    expect(scanFile(blob), isEmpty);
    expect(scanFile(write('repo/real.py', bad)).single.segment, 'todo');
    for (final name in ['build/o.py', '.venv/lib/t.py', 'node_modules/i.js']) {
      write(name, bad);
    }
    expect(
      [for (final p in walk(PythonPath(tmp.path))) p.name],
      ['blob.py', 'real.py'],
    );
  });

  test('exit codes and output', () {
    final clean = write('ok/ok.py', 'Path.home() / "src" / "todo"');
    final dirty = write('bad.py', 'Path.home() / "todo"');
    final (out, err) = (StringBuffer(), StringBuffer());
    int run(List<String> args) => runHomePaths(args, out: out, err: err);
    expect(run([]), 2);
    expect(run([clean]), 0);
    expect(out.toString(), isEmpty);
    expect(run([dirty]), 1);
    expect(out.toString(), startsWith('$dirty:1: builds ~/todo'));
    expect(out.toString(), contains('Did you mean ~/src/todo?'));
    out.clear();
    expect(run(['--all', tmp.path]), 1);
    expect(out.toString(), startsWith('bad.py:1: '));
    expect(run(['--all', '${tmp.path}/ok']), 0);
  });
}
