@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:test/test.dart';

/// `--changed`: only what the branch changed, as `scripts/tests/
/// test_dep_freshness_changed.py` asks of the shell version.
void main() {
  late Directory tmp;
  late String repo;
  late String exe;

  Future<void> git(List<String> args) async {
    final run = await Process.run('git', args, workingDirectory: repo);
    expect(run.exitCode, 0, reason: '${run.stderr}');
  }

  void write(String name, String version) =>
      File('$repo/$name/requirements.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('${name.split('/').last}==$version\n');

  /// The projects the gate looked at, out of all it was given.
  Future<Set<String>> seen(
    List<String> names, {
    String? at,
    Map<String, String> environment = const {},
  }) async {
    final run = await Process.run(
      exe,
      [
        '--changed',
        '--offline',
        '--json',
        for (final name in names) '$name/requirements.txt',
      ],
      workingDirectory: at ?? repo,
      environment: {
        'DEP_FRESHNESS_CACHE': '${tmp.path}/cache',
        'DEP_FRESHNESS_SHARED_ALLOWLIST': '${tmp.path}/none.yaml',
        ...environment,
      },
    );
    final out = run.stdout as String;
    if (out.trim().isEmpty) {
      expect(run.exitCode, 0, reason: '${run.stderr}');
      return {};
    }
    return {
      for (final name in ['one', 'two', 'new'])
        if (out.contains('"$name"')) name,
    };
  }

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('dep_changed');
    exe = '${tmp.path}/gate';
    final built = await Process.run('dart', [
      'compile',
      'exe',
      'bin/check_dependency_freshness.dart',
      '-o',
      exe,
    ]);
    expect(built.exitCode, 0, reason: '${built.stdout}${built.stderr}');
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  setUp(() async {
    repo = '${tmp.path}/repo';
    Directory(repo).createSync();
    await git(['init', '-q', '-b', 'main']);
    await git(['config', 'user.email', 't@example.invalid']);
    await git(['config', 'user.name', 't']);
    write('one', '0.1.0');
    write('two', '0.1.0');
    await git(['add', '.']);
    await git(['commit', '-q', '-m', 'init']);
    await git(['checkout', '-q', '-b', 'feature']);
  });
  tearDown(() => Directory(repo).deleteSync(recursive: true));

  test('nothing changed: nothing is checked', () async {
    expect(await seen(['one', 'two']), <String>{});
  });

  test('a change, in the working tree or committed', () async {
    write('one', '0.2.0');
    expect(await seen(['one', 'two']), {'one'});
    await git(['commit', '-q', '-am', 'bump']);
    expect(await seen(['one', 'two']), {'one'});
  });

  test('a new file, git knows it or not', () async {
    write('new', '0.1.0');
    expect(await seen(['one', 'new']), {'new'});
    await git(['add', '.']);
    expect(await seen(['one', 'new']), {'new'});
  });

  test('a name that git would quote', () async {
    write('zażółć/new', '0.1.0');
    expect(await seen(['one', 'zażółć/new']), {'new'});
  });

  test('no base, or not at the root: all of them', () async {
    expect(
      await seen(['one', 'two'], environment: {'DEP_FRESHNESS_BASE': 'gone'}),
      {'one', 'two'},
    );
    write('sub/one', '0.1.0');
    write('sub/two', '0.1.0');
    await git(['add', '.']);
    await git(['commit', '-q', '-m', 'sub']);
    await git(['checkout', '-q', '-B', 'main']);
    expect(await seen(['one', 'two'], at: '$repo/sub'), {'one', 'two'});
  });
}
