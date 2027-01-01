import 'dart:io';
import 'dart:math';

import 'package:devstats/src/cli.dart';
import 'package:devstats/src/git.dart';
import 'package:devstats/src/numstat.dart';
import 'package:test/test.dart';

import 'support.dart';

/// What Python does in another way: see `CLAUDE.md`.
void main() {
  late Repos repos;
  setUp(() => repos = Repos(Random(1)));
  tearDown(() => repos.remove());

  /// A repo with one commit of [count] lines.
  String repo(String name, {int count = 30}) {
    final at = '${repos.src}/$name';
    Directory(at).createSync();
    repos.git(at, ['init', '-q', '-b', 'main']);
    File('$at/app.py').writeAsStringSync('x\n' * count);
    repos
      ..git(at, ['add', '-A'])
      ..git(at, ['commit', '-q', '-m', name], time: noon - 86400);
    return at;
  }

  Future<(int, String, String)> run(List<String> more) async {
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = await runDevstats(
      ['compare', '--root', repos.src, ...more],
      now: noon.toDouble(),
      out: out,
      err: err,
    );
    return (code, '$out', '$err');
  }

  test('a repo that git cannot walk is left out, the others count', () async {
    repo('good');
    final bad = repo('bad', count: 9000);
    final head = repos.git(bad, ['rev-parse', 'HEAD']);
    File(
      '$bad/.git/objects/${head.substring(0, 2)}/${head.substring(2)}',
    ).deleteSync();
    final (code, out, err) = await run(['--by-repo']);
    expect(code, 0);
    expect(err, startsWith('warning: bad: '));
    expect(err, endsWith(', skipped\n'));
    expect('\n'.allMatches(err), hasLength(1));
    expect(out, contains('| 30 d | raw | 1 |'));
  });

  test('a file that cannot be written is one line', () async {
    repo('good');
    File('${repos.folder.path}/file').createSync();
    final (code, _, err) = await run([
      '--html=${repos.folder.path}/file/page.html',
    ]);
    expect(code, 1);
    expect(err, startsWith('devstats: ${repos.folder.path}/file'));
    expect('\n'.allMatches(err), hasLength(1));
  });

  test('without git there is one line, not one for each repo', () async {
    repo('good');
    final done = await Process.run(
      // A compiled suite runs on `dartaotruntime`; `dart` is next to it.
      '${File(Platform.resolvedExecutable).parent.path}/dart',
      ['bin/devstats.dart', 'compare', '--root', repos.src],
      environment: {'PATH': repos.src},
    );
    expect(done.exitCode, 1, reason: '${done.stderr}');
    expect(done.stderr, startsWith('devstats: git does not start: '));
    await expectLater(git(repos.src, ['nope']), throwsA(isA<GitError>()));
  });

  test('the sign between two commits may be in a subject or a file name', () {
    final sha = 'a' * 40;
    final odd = '\x1e$sha\x1f5\x1fA@x.pl\x1f4\x1fodd \x1e sign';
    const files = '\x00\n1\t2\tb\x1ec.py\x00';
    final next = '\x1e$sha\x1f6\x1fa@x.pl\x1f5\x1fnext';
    final commits = parseLog('$odd$files$next');
    expect([for (final one in commits) one.subject], ['odd \x1e sign', 'next']);
    expect(commits.first.files.single.path, 'b\x1ec.py');
    expect(commits.first.churn, 3);
  });
}
