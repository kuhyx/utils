/// Runs the Python twin on the same random repos, for as long as it exists.
@TestOn('linux')
library;

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/no_actions.dart';
import 'package:repo_contract/src/sources.dart';
import 'package:repo_contract/src/stacks.dart';
import 'package:repo_contract/src/visibility.dart';
import 'package:test/test.dart';

import 'twin.dart';

const String _driver = '''
import json, os, sys
from pathlib import Path
from repo_contract import no_actions, sources as s, stacks, visibility
for name, doc, event in json.load(sys.stdin):
    repo = Path(name)
    os.environ.update(event)
    found = stacks.detect_stacks(repo)
    ci = s.ci_commands(repo)
    print(json.dumps([found, stacks.has_tests(repo, found),
      s.doc_commands(doc), sorted(s.make_targets(repo)),
      s.package_scripts(repo), ci, [s.first_match(k, ci + s.doc_commands(doc))
      for k in ("run", "test", "lint", "coverage")],
      no_actions.problems(repo), visibility.origin_name(repo),
      visibility.ci_says_public(repo)]))
''';

const _workflow =
    'jobs:\n  a:\n    steps:\n      - run: pytest -q --cov\n'
    '        run:  ruff check . \n      - run: |\n          bats x\n'
    r'      - run: echo ${{ x }}'
    '\n  run: cargo nextest run\u00a0\n';
const _makefile = 'run: x\n\tgo\nvar:=3\ntest-all: y\na.b:\n x: z\nrun:\n';
const Map<String, List<String>> _files = {
  'pubspec.yaml': ['name: x'],
  'project.godot': [''],
  'settings.gradle.kts': [''],
  'setup.cfg': [''],
  'go.mod': [''],
  'package.json': [
    '', '{}', '[1]', '{"scripts": 3}', '{"scripts": {"test": "vitest"}}', //
    '{"scripts": {"test": "echo no test specified", "dev": "x"}}', '{"a": 1',
    '{"scripts": {"\u017c": ["a"], "start": null}}',
  ],
  'Makefile': [_makefile, '', 'run:=2\ncov:\n'],
  '.github/workflows/b.yml': [_workflow],
  '.github/workflows/a.yaml': [_workflow, ''],
  '.github/workflows/.yaml.xml': [_workflow],
  '.github/workflows/c.txt': [_workflow],
  'run.sh': ['x'],
  'a/b/c/d/deep.sh': ['x'],
  'a/b/c/d/e/deeper.sh': ['x'],
  'build/x.sh': ['x'],
  'a/test_x.py': ['x'],
  'a/x_test.dart': ['x'],
  'src/spec/x': ['x'],
  'a/.bats': ['x'],
  'tests': ['a file'],
  'event.json': [
    '{"repository": {"private": false}}',
    '{"repository": {"private": true}}', //
    '{"repository": {}}', '{', '{}',
  ],
  '.git/config': [
    '[core]\n[remote "origin"]\n\turl = git@github.com:kuhyx/some.repo.git\n',
    '[core]\n[remote "origin"]\n\turl = https://github.com/kuhyx/x-y/\n',
    '[core]\n',
  ],
  '.git/HEAD': ['ref: refs/heads/main\n'],
  '.git/objects/x': [''],
  '.git/refs/x': [''],
};

void main() {
  test('random repos are read alike', () async {
    final random = seeded();
    final root = scratch();
    final repos = randomRepos(random, root, cases(300), _files, chance: 0.25);
    const doc =
        'Run `pytest -q x` or `/abs path` and `~/b c`, `one`, ``, '
        '`ruff check .`, `a\nb c` `go test ./... -cover` `npm run dev`.';
    final input = [
      for (final repo in repos)
        (
          repo.text,
          mutated(random, [doc]),
          {
            'GITHUB_EVENT_PATH': pick(random, ['', '${repo.text}/event.json']),
            'GITHUB_WORKSPACE': pick(random, [
              '', repo.text, '${repo.text}/../r1', '${repo.text}/a/..', //
            ]),
          },
        ),
    ];
    final theirs = await python(_driver, [
      for (final (repo, text, event) in input) [repo, text, event],
    ]);
    for (final (i, (name, text, event)) in input.indexed) {
      final repo = PythonPath(name);
      final stacks = detectStacks(repo);
      final (ci, docs) = (ciCommands(repo), docCommands(text));
      final mine = [
        stacks, hasTests(repo, stacks), docs, //
        targetsOf(repo).toList()..sort(compareByCodePoint),
        packageScripts(repo), ci,
        [
          for (final key in ['run', 'test', 'lint', 'coverage'])
            firstMatch(key, [...ci, ...docs]),
        ],
        actionProblems(repo), originName(repo),
        ciSaysPublic(repo, environment: event),
      ];
      expect(plain(mine), theirs[i], reason: '$name $event $text');
    }
  });
}
