/// Compares what the installer, bootstrap, hook_sync and the sweep print and
/// write with their Python twins, on two copies of the same random repos.
@TestOn('linux')
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/bootstrap.dart';
import 'package:repo_contract/src/hook_sync.dart';
import 'package:repo_contract/src/install.dart';
import 'package:repo_contract/src/sweep.dart';
import 'package:repo_contract/src/utils_root.dart';
import 'package:test/test.dart';

import 'twin.dart';

const String _driver = '''
import contextlib, io, json, sys
from pathlib import Path
from repo_contract import bootstrap, hook_sync, install, sweep
sweep.public_names = lambda: frozenset(["r1", "r2", "r3"])
run = {
    "bootstrap": bootstrap.main,
    "install": install.main,
    "hook_sync": lambda a: hook_sync.main(a[1:], [Path(a[0])]),
    "sweep": lambda a: sweep.main(a[1:], [Path(a[0])]),
}
for name, args in json.load(sys.stdin):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stderr(err), contextlib.redirect_stdout(out):
        try: code = run[name](args)
        except (ValueError, OSError): code = 1; print("crash", file=err)
    print(json.dumps([code, out.getvalue(), err.getvalue()]))
''';

const String _config = r'''
# why
repos:
  - repo: https://example.com/x
    rev: v1
    hooks:
      - id: x
  - repo: local
    hooks:
      # The gate.
      - id: repo-contract
        name: old
        entry: scripts/check_repo_contract.sh
        files: ^old$

      - id: agent-ready
        entry: scripts/check_agent_ready.sh
  - repo: https://example.com/y
    hooks:
      - id: y
''';
const String _empty = 'repos:\n  - repo: local  \n    hooks:\n      - id: z\n';
const String _doc = '''
# App

## Commands
- run: `make run`

- test: `pytest -q`


## Next
text''';
const String _pubspec = 'dependencies:\n  flutter:\n    sdk: flutter\n';

/// Every name under [root] with its mode and text.
Map<String, String> _tree(String root) => {
  for (final entry in Directory(
    root,
  ).listSync(recursive: true, followLinks: false))
    if (!entry.path.contains('/.git/'))
      entry.path.substring(root.length): switch (entry) {
        final Link link => 'link ${link.targetSync()}',
        final File file =>
          '${file.statSync().modeString()} ${pythonReadText(file.path)}',
        _ => 'folder',
      },
};

void main() {
  setUpAll(() => utilsRoot = PythonPath(Directory('..').absolute.path));

  test('repos get the same gates', () async {
    final random = seeded();
    final top = scratch();
    final ours = Directory('${top.path}/dart')..createSync();
    final shim = pythonReadText(template('check_repo_contract.shim.sh').text)!;
    final repos = randomRepos(random, ours, cases(200), {
      '.pre-commit-config.yaml': [
        _config, _config, _empty, 'repos: []\n', //
        _config.replaceFirst('- id: repo', '-  id: repo'),
        _config.replaceAll('      - id: agent-ready\n', ''),
        for (var i = 0; i < 6; i++) mutated(random, [_config, _empty], most: 2),
      ],
      'CLAUDE.md': [
        _doc, _doc, '# App', '# App\n', '# App\n\n', '\n', //
        '```\n## Commands\n```\n', '$_doc\n- lint: `x`\n## Commands\n',
      ],
      'AGENTS.md': [_doc, 'x'],
      'scripts/check_repo_contract.sh': [shim, 'old'],
      'scripts/check_agent_ready.sh': ['old'],
      'scripts/test_changed.sh': ['\x01pytest -q'],
      'repo_contract/check.py': [''],
      'package.json': ['{"scripts": {"build": "vite build"}}'],
      'index.html': ['<p>Two words</p>'],
      'vite.config.ts': ["outDir: 'out'", "outDir: '/abs'"],
      'repo-contract.toml': [
        '[agent_ready]\nurl = "https://x.y"\nfiles = "it\'s"\n',
        '[agent_ready]\nskip = "why"\n', '[agent_ready]\nx = 1\n', //
        '[one_word]\ncontent = ["x"]', '',
      ],
      'pubspec.yaml': [_pubspec],
      'android/x': [''],
      'app/pubspec.yaml': [_pubspec],
      'app/android/x': [''],
      'app/test/a_test.dart': [''],
      '.b/pubspec.yaml': [_pubspec],
      '.b/android/x': [''],
      'pyproject.toml': [''],
      'tests/test_a.py': [''],
      'go.mod': [''],
      'project.godot': [''],
    });
    for (final repo in repos) {
      if (random.nextInt(10) == 0) {
        final doc = File('$repo/CLAUDE.md');
        if (!doc.existsSync()) Link(doc.path).createSync('docs.md');
      }
      if (random.nextInt(20) > 0) {
        Process.runSync('git', ['init', '-q', repo.text]);
        final url = 'git@x.y:kuhyx/${repo.name}.git';
        Process.runSync('git', ['-C', repo.text, 'remote', 'add', 'o', url]);
      }
    }
    final theirsAt = '${top.path}/python';
    Process.runSync('cp', ['-a', ours.path, theirsAt]);

    const ways = [
      ['--check'],
      ['--no-bootstrap'],
      <String>[],
    ];
    final jobs = <(String, List<String>)>[
      ('sweep', ['', '--dry-run']),
      ('hook_sync', ['']),
      for (final repo in repos) ...[
        for (var n = random.nextInt(3); n >= 0; n--)
          random.nextInt(3) == 0
              ? (
                  'bootstrap',
                  [
                    '--repo', '/${repo.name}', //
                    if (random.nextBool()) '--write',
                  ],
                )
              : ('install', ['/${repo.name}', ...pick(random, ways)]),
      ],
      ('hook_sync', ['', '--apply']),
      ('hook_sync', ['']),
      ('sweep', ['', '--out', '/r0/SWEEP.md']),
    ];
    List<String> at(String root, List<String> args) => [
      for (final arg in args)
        if (arg.isEmpty || arg.startsWith('/')) '$root$arg' else arg,
    ];

    final theirs = await python(_driver, [
      for (final (name, args) in jobs) [name, at(theirsAt, args)],
    ]);
    String rough(Object? text) => '$text'
        .replaceAll(theirsAt, ours.path)
        .replaceAll(RegExp('not valid TOML: .*'), 'not valid TOML');
    final codes = <Object?>{};
    for (final (i, (name, args)) in jobs.indexed) {
      final (out, err) = (StringBuffer(), StringBuffer());
      final words = at(ours.path, args);
      final roots = [PythonPath(ours.path)];
      final code = switch (name) {
        'bootstrap' => runBootstrap(words, out: out, err: err),
        'install' => runInstall(words, out: out, err: err),
        'hook_sync' => runHookSync(
          words.sublist(1),
          roots: roots,
          out: out,
          err: err,
        ),
        _ => runSweep(
          words.sublist(1),
          roots: roots,
          public: const {'r1', 'r2', 'r3'},
          out: out,
          err: err,
        ),
      };
      final [theirCode, theirOut, theirErr] = theirs[i]! as List;
      final reason = '$name $words\n$err';
      codes.add('$name $code');
      expect(code, theirCode, reason: '$reason\n$theirErr');
      if (theirErr == 'crash\n') {
        codes.add('crash');
        continue; // Dart says why, and what it had written by then.
      }
      expect(rough(out), rough(theirOut), reason: reason);
      expect(rough(err), rough(theirErr), reason: reason);
    }
    final (mine, other) = (_tree(ours.path), _tree(theirsAt));
    expect(mine.keys.toSet(), other.keys.toSet());
    for (final MapEntry(:key, :value) in mine.entries) {
      expect(rough(value), rough(other[key]), reason: key);
    }
    expect(
      codes,
      containsAll([
        'install 0', 'install 1', 'install 2', 'bootstrap 0', //
        'bootstrap 2', 'crash', 'hook_sync 1', 'sweep 0',
      ]),
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
