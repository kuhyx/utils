/// Runs the Python twin on the same random code, pages and repos, for as long
/// as it exists.
@TestOn('linux')
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/component_css.dart';
import 'package:repo_contract/src/component_dart.dart';
import 'package:repo_contract/src/component_styles.dart';
import 'package:repo_contract/src/utils_root.dart';
import 'package:test/test.dart';

import 'twin.dart';

/// The texts in the tests of the Python twin are the samples.
const String _strings = '''
import ast, json, sys
from pathlib import Path
for name in json.load(sys.stdin):
    tree = ast.parse(Path(name).read_text())
    print(json.dumps([n.value for n in ast.walk(tree)
      if isinstance(n, ast.Constant) and isinstance(n.value, str) and n.value]))
''';
const String _looks = '''
import json, sys
from repo_contract.component_css import companions, css_looks, page_looks
from repo_contract.component_dart import dart_looks
for code, page, beside in json.load(sys.stdin):
    own = frozenset(beside)
    print(json.dumps([dart_looks(code), css_looks(page, own),
      page_looks(page, own), sorted(companions(page))]))
''';
const String _styles = '''
import json, sys
from pathlib import Path
from repo_contract.component_styles import problems
for repo in json.load(sys.stdin):
    print(json.dumps(problems(Path(repo))))
''';

Future<List<String>> _samples(String name) async {
  final found = await python(_strings, ['../repo_contract/tests/$name.py']);
  return (found.single! as List).cast<String>();
}

void main() {
  test('looks are found alike', () async {
    final random = seeded();
    final code = await _samples('test_component_dart');
    final pages = [
      ...await _samples('test_component_css'),
      ...await _samples('test_component_styles'),
    ];
    final input = [
      for (var i = 0; i < cases(4000); i++)
        [
          [
            for (var n = 1 + random.nextInt(3); n > 0; n--)
              mutated(random, code, extra: ['\n', '(', ')', ': ', '[', 'ą']),
          ].join('\n'),
          [
            for (var n = 1 + random.nextInt(3); n > 0; n--)
              mutated(random, pages, extra: ['\n', '<', '>', '"', '{', '}']),
          ].join('\n'),
          [if (random.nextBool()) 'mine', if (random.nextBool()) 'row'],
        ],
    ];
    final theirs = await python(_looks, input);
    List<Object> rows(List<(int, String)> looks) => [
      for (final (line, kind) in looks) [line, kind],
    ];
    for (final (i, [code as String, page as String, own as List])
        in input.indexed) {
      final beside = own.cast<String>().toSet();
      final mine = [
        rows(dartLooks(code)),
        rows(cssLooks(page, beside)),
        rows(pageLooks(page, beside)),
        companions(page).toList()..sort(compareByCodePoint),
      ];
      expect(mine, theirs[i], reason: '$code\n=====\n$page\n$own');
    }
  });

  test('repos are judged alike', () async {
    utilsRoot = PythonPath(Directory('..').resolveSymbolicLinksSync());
    final random = seeded();
    final code = await _samples('test_component_dart');
    final pages = await _samples('test_component_css');
    final css = File('../web_ui/dist/ui.css').readAsStringSync();
    List<String> some(List<String> samples) => [
      for (var i = 0; i < 40; i++)
        [for (var n = random.nextInt(60); n >= 0; n--) mutated(random, samples)]
            .join('\n'),
    ];
    const pins = [
      'design_system-v0.16.0', 'x\n  ref: design_system-v0.15.9', //
      '# design_system-v0.13.1\n a-design_system-v1.0.0', 'name: x',
      'design_system-v0.20.0\ndesign_system-v0.6.9',
    ];
    const packages = [
      '{"dependencies": {"svelte": "1", "x": "web_ui-v0.17.0"}}',
      '{"dependencies": {"react" : "1"}}',
      '{"a": "web_ui-v0.14.12"}',
      '{}',
    ];
    const bodies = [
      '<html><body><p>Hi</p></body></html>',
      '<link href="ui.css"><body>Hi',
      '<body><script>x</script></body>',
      '<script type="module" src="a.js"></script><body>Hi',
      '<body>Hi<script src="flutter_bootstrap.js"></script>',
      'text only',
    ];
    final repos = randomRepos(random, scratch(), cases(300), {
      'pubspec.yaml': pins,
      'app/pubspec.yaml': pins,
      'lib/main.dart': ['void main() => runApp(x);', ...some(code)],
      'lib/mbank_form_mock.dart': some(code),
      'app/lib/a.dart': ['runAppX()', ...some(code)],
      'app/test/a.dart': some(code),
      'package.json': packages,
      'site/package.json': packages,
      'site/index.html': bodies,
      'site/src/A.svelte': some(pages),
      'site/src/a.css': some(pages),
      'index.html': bodies,
      'docs/index.html': bodies,
      'docs/a.svelte': some(pages),
      '.x/a.html': bodies,
      'dist-1/a.html': bodies,
      'web_ui/a.html': bodies,
      'b.scss': some(pages),
      'ui.css': [css, '$css ', 'a{}'],
      'site/components-controls.css': ['a{}'],
      'żó/page.html': bodies,
    }, chance: .25);
    for (final repo in repos) {
      Process.runSync('git', ['init', '-q', repo.text]);
      Process.runSync('git', ['-C', repo.text, 'add', '-A']);
    }
    final theirs = await python(_styles, [for (final r in repos) r.text]);
    for (final (i, repo) in repos.indexed) {
      expect(styleProblems(repo), theirs[i], reason: repo.text);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('the named repos are left alone, as in Python', () async {
    final root = scratch().path;
    final repos = <PythonPath>[];
    for (final name in [
      'archive', 'kaliszpsycholog-site', 'teatr-pw', 'teatr-pw-pytania', //
    ]) {
      final home = '$root/$name';
      Process.runSync('git', ['init', '-q', home]);
      File('$home/index.html').writeAsStringSync('<body><button>Hi</button>');
      Process.runSync('git', ['-C', home, 'add', '-A']);
      repos.add(PythonPath(home));
    }
    final ours = [for (final repo in repos) styleProblems(repo)];
    expect(ours, await python(_styles, [for (final r in repos) r.text]));
    expect(
      [for (final found in ours) found.isEmpty],
      [true, true, true, false],
    );
  });
}
