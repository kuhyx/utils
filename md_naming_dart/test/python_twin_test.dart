/// Runs the Python twin on the same tree, for as long as it exists.
@TestOn('linux')
library;

import 'dart:io';
import 'dart:math';

import 'package:md_naming/md_naming.dart';
import 'package:test/test.dart';

const List<String> folders = [
  'src', 'build', 'buildings', 'vendor', '.github', '.claude', '.agents', //
  'ios/Runner', 'ios', 'generated', 'l10n', 'aur', '.nvm', '2026-01-02-x',
  '2026-1-2-x', 'docs', '.utils', 'env', 'Library', 'android/app/src', 'ż',
];
const List<String> stems = [
  'README', 'CLAUDE', 'DOCS', 'TODO', 'SKILL', 'AGENTS', 'LICENSE', 'notes', //
  'readme', 'CHANGELOG', 'x.generated', 'ignored', 'é', 'a b',
];
const List<String> tails = ['', '-a', '.b', ' c', 'S'];
const List<String> ends = ['.md', '.md', '.MD', '.markdown', '.txt', '.d.ts'];

void main() {
  test('2000 random files give the same report', () async {
    final repo = Directory.systemTemp.createTempSync('md_twin');
    addTearDown(() => repo.deleteSync(recursive: true));
    Process.runSync('git', ['init', '-q', repo.path]);
    // Python misses an ignored file when git quotes its name: a bug that the
    // Dart one does not share.
    Process.runSync('git', [
      ...['-C', repo.path, 'config', 'core.quotePath', 'false'],
    ]);
    File('${repo.path}/.gitignore').writeAsStringSync('ignored*\nios/\n');
    final random = Random(5);
    String one(List<String> from) => from[random.nextInt(from.length)];
    final files = <String>{};
    while (files.length < 2000) {
      final name = [
        for (var n = random.nextInt(4); n > 0; n--) one(folders),
        '${one(stems)}${one(tails)}${one(ends)}',
      ].join('/');
      if (files.add(name)) {
        File('${repo.path}/$name').createSync(recursive: true);
      }
    }
    for (final args in [
      ['--all'],
      [...files, 'gone.md', './docs//README.md', 'src/../TODO.md'],
      ['src'],
      <String>[],
    ]) {
      final python = Process.runSync('python3', [
        '${Directory.current.parent.path}/md_naming/check.py',
        ...args,
      ], workingDirectory: repo.path);
      final (out, err) = (StringBuffer(), StringBuffer());
      final code = await runMdNaming(args, out: out, err: err, cwd: repo.path);
      expect(code, python.exitCode);
      expect(out.toString(), python.stdout);
      if (code != 2) {
        expect(
          err.toString().split('\n'),
          python.stderr.toString().split('\n'),
        );
      }
    }
  });
}
