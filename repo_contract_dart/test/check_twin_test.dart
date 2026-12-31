/// Compares the whole gate with its Python twin: on random repos, and with
/// `REPOS=a:b` on real ones.
@TestOn('linux')
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/check.dart';
import 'package:repo_contract/src/utils_root.dart';
import 'package:test/test.dart';

import 'samples.dart';
import 'twin.dart';

const String _driver = '''
import contextlib, io, json, sys
from pathlib import Path
from repo_contract.check import main, violations
for repo in json.load(sys.stdin):
    err = io.StringIO()
    with contextlib.redirect_stderr(err): code = main(["--repo", repo])
    out = [code, err.getvalue() if code != 2 else ""]
    if code != 2: out += violations(Path(repo), public=True)
    print(json.dumps(out))
''';
const String _good = '''
# App
## Commands
- run: `make run`
- test: `pytest -q`
- test-changed: `scripts/test_changed.sh`
- lint: `ruff check .`
- coverage: `pytest --cov`
- coverage-gaps: `coverage-gaps coverage.json`
''';

void main() {
  setUpAll(() => utilsRoot = PythonPath(Directory('..').absolute.path));

  test('repos are checked alike', () async {
    final random = seeded();
    const noTests = '''
## Commands
- run: `a`
- test: n/a: no tests
- test-changed: n/a: none
- lint: `b`
- coverage: n/a: none
- coverage-gaps: n/a: none
''';
    final repos = randomRepos(random, scratch(), cases(150), {
      'CLAUDE.md': [
        for (var i = 0; i < 12; i++) _good,
        for (var i = 0; i < 6; i++) mutated(random, [_good, noTests], most: 2),
        noTests, noTests, '# None\n', //
        _good.replaceFirst('`coverage-gaps cov', '`python gaps.py cov'),
        _good.replaceFirst('`coverage-gaps coverage.json`', 'n/a: why'),
        _good.replaceFirst('`scripts/test_changed.sh`', 'n/a: why'),
        _good.replaceFirst('pytest -q', 'pytest -v'),
      ],
      'AGENTS.md': ['x'],
      'scripts/test_changed.sh': [
        '\x01pytest -q',
        'pytest -q',
        '\x01pytest -v',
      ],
      'tests/test_a.py': ['x = 1\n'],
      'pyproject.toml': ['[project]\nname = "x"\n'],
      'package.json': ['{"scripts": {"test": "vitest run", "build": "b"}}'],
      'src/index.html': ['<p>Two words</p>', '<p>One</p>'],
      '.github/workflows/a.yml': ['on: push\n'],
      'repo-contract.toml': [
        '[site_app]\nskip = "why"\n', '[one_word]\ncontent = ["src/**"]\n', //
      ],
      'pubspec.yaml': [
        'name: a\ndependencies:\n  flutter:\n    sdk: flutter\n',
      ],
      'android/app/src/main/AndroidManifest.xml': manifestSamples,
    }, chance: 0.4);
    for (final (i, repo) in repos.indexed) {
      if (i % 20 == 19) continue;
      Process.runSync('git', ['init', '-q', repo.text]);
      if (i.isEven) Process.runSync('git', ['-C', repo.text, 'add', '-A']);
      if (i % 9 == 0 && !File('$repo/CLAUDE.md').existsSync()) {
        Link('$repo/CLAUDE.md').createSync(i.isOdd ? 'AGENTS.md' : 'none');
      }
      if (i % 25 == 3) File('$repo/CLAUDE.md').writeAsBytesSync([255, 254]);
    }
    final real = Platform.environment['REPOS'] ?? '';
    final input = [
      for (final repo in repos) repo.text,
      if (real.isNotEmpty) ...real.split(':'),
    ];
    final theirs = await python(_driver, input);
    for (final (i, repo) in input.indexed) {
      final err = StringBuffer();
      final code = runRepoContract(['--repo', repo], err: err);
      final mine = [code, if (code == 2) '' else '$err'];
      if (code != 2) {
        final (found, stacks) = violations(PythonPath(repo), public: true);
        mine.addAll([found, stacks]);
      }
      expect(mine, theirs[i], reason: repo);
    }
    final codes = {for (final row in theirs) (row! as List).first};
    expect(codes, containsAll([0, 1, 2]));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
