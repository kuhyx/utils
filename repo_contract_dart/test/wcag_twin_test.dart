/// Runs the Python twin on the same random texts and repos, for as long as it
/// exists.
@TestOn('linux')
library;

import 'dart:io';

import 'package:repo_contract/src/wcag.dart';
import 'package:test/test.dart';

import 'twin.dart';

const String _samples = '''
import json
from repo_contract.tests.test_wcag import BAD, GOOD
print(json.dumps([text for _, text in BAD + GOOD]))
''';
const String _faults = '''
import json, sys
from repo_contract.wcag import faults
for suffix, text in json.load(sys.stdin):
    print(json.dumps(faults(suffix, text)))
''';
const String _problems = '''
import json, sys
from pathlib import Path
from repo_contract.wcag import problems
for repo in json.load(sys.stdin):
    print(json.dumps(problems(Path(repo))))
''';

void main() {
  late List<String> texts;
  setUpAll(() async {
    texts = ((await python(_samples, [])).single! as List).cast<String>();
  });

  test('faults are found alike', () async {
    final random = seeded();
    const kinds = ['.html', '.tsx', '.css', '.scss', '.svelte', '.dart'];
    final input = [
      for (var i = 0; i < cases(4000); i++)
        [
          kinds[random.nextInt(kinds.length)],
          [
            for (var n = 1 + random.nextInt(4); n > 0; n--)
              mutated(random, texts, extra: ['\n', '<', '>', '"', '{', '}']),
          ].join('\n'),
        ],
    ];
    final theirs = await python(_faults, input);
    for (final (i, [suffix, text]) in input.indexed) {
      final mine = [
        for (final (line, kind) in wcagFaults(suffix, text)) [line, kind],
      ];
      expect(mine, theirs[i], reason: '$suffix\n$text');
    }
  });

  test('repos are judged alike', () async {
    final random = seeded();
    const starts = [
      'void main() => runApp(x);',
      'void main() => runLock(x, y);',
      'x',
      'runAppX()',
    ];
    const tests = ['expectWcagAaa(tester)', 'x'];
    final repos = randomRepos(random, scratch(), cases(300), {
      'pubspec.yaml': ['name: a'],
      'app/pubspec.yaml': ['name: b'],
      'lib/main.dart': starts,
      'app/lib/a.dart': [...starts, ...texts],
      'test/a_test.dart': tests,
      'app/test/b/a_test.dart': tests,
      'index.html': texts,
      'web/index.html': ['flutter_bootstrap.js', ...texts],
      'src/A.svelte': texts,
      'docs/a.html': texts,
      'a.css': ['p { text-align: justify }\n' * 14, ...texts],
      'scripts/check_agent_ready.sh': [''],
      '.pre-commit-config.yaml': ['- id: agent-ready', 'repos: []'],
      'repo-contract.toml': [
        '[wcag]\nskip = "why"', '[wcag]\nskip = " "', '[wcag]\ndist = "."', //
        '[agent_ready]\nskip = "why"', '[agent_ready]\ndist = "d"',
        'wcag = 1', '[wcag\n', '[wcag]\nurl = "http://x"',
        '[site_app]\nskip = "no browser version of it"',
      ],
    }, chance: .4);
    for (final repo in repos) {
      Process.runSync('git', ['init', '-q', repo.text]);
      Process.runSync('git', ['-C', repo.text, 'add', '-A']);
    }
    final theirs = await python(_problems, [for (final r in repos) r.text]);
    for (final (i, repo) in repos.indexed) {
      expect(wcagProblems(repo), theirs[i], reason: repo.text);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
