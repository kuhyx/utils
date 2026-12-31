/// Compares the whole one-word rule and its edit hook with their Python twins:
/// on random files, on random repos, and with `REPOS=a:b` on real ones.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/fnmatch.dart';
import 'package:repo_contract/src/one_word.dart';
import 'package:repo_contract/src/one_word_hook.dart';
import 'package:test/test.dart';

import 'python_samples.dart';
import 'twin.dart';

const String _judge = '''
import json, sys
from repo_contract.one_word import judge
for name, src in json.load(sys.stdin):
    print(json.dumps(list(judge(name, src, frozenset(["Cs Coach", "Todo"])))))
''';
const String _match = '''
import json, sys
from fnmatch import fnmatchcase
for name, glob in json.load(sys.stdin): print(json.dumps(fnmatchcase(name, glob)))
''';
const String _repos = '''
import contextlib, io, json, sys
from pathlib import Path
from repo_contract.one_word import main, problems
for repo in json.load(sys.stdin):
    out = io.StringIO()
    with contextlib.redirect_stdout(out): code = main(["--repo", repo])
    print(json.dumps([code, out.getvalue(), problems(Path(repo))]))
''';
const String _hook = '''
import json, sys
from repo_contract.one_word_hook import report
for event in json.load(sys.stdin): print(json.dumps(report(event)))
''';
const List<String> _names = [
  'lib/a.dart', 'a.kt', 'b.java', 'src/x.gd', 'x.lua', 'x.luau', 'x.ts', //
  'x.js', 'x.mjs', 'x.tsx', 'x.jsx', 'x.vue', 'x.svelte', 'x.astro', 'x.html',
  'app/src/main/res/values/strings.xml', 'app/src/main/AndroidManifest.xml',
  'l10n/en.arb', 'src/locales/pl.json', 'data.json', 'main.tscn', 'run.sh',
  'x.py', 'x.py', 'x.py', 'test/a.dart', 'docs/x.html', 'a.min.js', 'a.txt',
];
const List<String> _code = [
  '''
import 'package:flutter/material.dart';
final a = Text('Two words');
''',
  'import "androidx.compose.x"\nText("Two words")\n',
  '''
---
const title = "Two words";
---
<p>Ab cd</p>
<script>
el.textContent = "Ef gh";
</script>
''',
  '''
<script src="a">x.title = "No no"</script><SCRIPT>x.title = "A yes ok"</SCRIPT>
''',
  'Text(widget.spoken); word: a.spoken, tooltip: spoken',
  '''
import tkinter
Label(root, text="Two words", name="some id here")
x = ["notify-send", "-u", "Big text", f"a {b} cd ef"]
''',
  '''
from gatelock import Gate
root = Tk()
root.title("Cs Coach now")
a.b.why = "one two"
a().b.why = "one two"
label["text"] = "one two"
def f():
    "a docstring here"
    msg = "one two"
    raise ValueError(msg)
return_ = "x y" if a else "zw zv"
''',
  r'''
import textual
Button("Press this", font=("DejaVu Sans", 12, "bold"))
log.info("one two")
re.compile("one two")
d.strftime("one two")
page = "one\n<b>One two</b>"
x = {"title": "one two", "path": "a b"}
def g(): return "one" + " two"
assert x, "one two"
''',
  '''
<resources><string name="app_name">My App</string>
<string name="b">My App two words</string></resources>
''',
  '{"title": "Two words", "more": ["one two"]}',
];

Future<List<String>> _samples() async {
  final found = await python('''
import ast, json, sys
from pathlib import Path
json.load(sys.stdin)
tree = ast.parse(Path("../repo_contract/tests/test_one_word.py").read_text())
print(json.dumps([n.value for n in ast.walk(tree)
  if isinstance(n, ast.Constant) and isinstance(n.value, str) and n.value]))
''', null);
  return [...(found.single! as List).cast<String>(), ..._code];
}

List<Object> _rows(String name, String src) => [
  for (final (:line, :text) in judge(name, src, {'Cs Coach', 'Todo'}))
    [line, text],
];

void _git(String repo, List<String> words) {
  final done = Process.runSync('git', ['-C', repo, ...words]);
  expect(done.exitCode, 0, reason: '${done.stderr}');
}

void main() {
  test('files are judged alike', () async {
    final random = seeded();
    final samples = await _samples();
    final pythons = [
      for (final text in samples)
        if (text.contains('import ')) text,
      ...pythonSamples,
      for (var i = 0; i < 40; i++)
        for (final text in _code)
          if (text.contains('import ') && !text.contains("'package")) text,
    ];
    final input = [
      for (final name in _names)
        for (final src in samples) [name, src],
      for (var i = 0; i < cases(6000); i++)
        () {
          final name = pick(random, _names);
          final python = name == 'x.py';
          final from = python ? pythons : samples;
          final join = !python && random.nextInt(3) == 0 ? ' ' : '\n';
          return [
            name,
            [
              for (var n = random.nextInt(4); n >= 0; n--)
                mutated(
                  random,
                  from,
                  most: random.nextInt(python ? 2 : 3),
                  extra: ['🗃'],
                ),
            ].join(join),
          ];
        }(),
    ];
    final theirs = await python(_judge, input);
    var some = 0;
    for (final (i, [name, src]) in input.indexed) {
      expect(_rows(name, src), theirs[i], reason: '$name\n$src');
      if (name == 'x.py' && (theirs[i]! as List).isNotEmpty) some++;
    }
    expect(some, greaterThan(100));
  });

  test('globs match alike', () async {
    final random = seeded();
    String word(String signs) => [
      for (var n = random.nextInt(7); n > 0; n--) pick(random, signs.split('')),
    ].join();
    final input = [
      for (var i = 0; i < cases(20000); i++)
        [word('abc/-]!^.\n'), word(r'abc/**??[[]]!^--.\')],
    ];
    final theirs = await python(_match, input);
    for (final (i, [name, glob]) in input.indexed) {
      expect(fnmatch(name, glob), theirs[i], reason: jsonEncode([name, glob]));
    }
  });

  test('repos are judged alike', () async {
    final random = seeded();
    final samples = await _samples();
    final root = scratch();
    final repos = randomRepos(random, root, cases(60), {
      for (final name in _names.toSet())
        name: [
          for (var i = 0; i < 4; i++) mutated(random, samples, most: 2),
          ..._code,
        ],
      'src/lessons/a.html': ['<p>Two words</p>'],
      'repo-contract.toml': [
        '[one_word]\nnames = ["Two words", 3, true]\n',
        '[one_word]\nnames = "Two"\ncontent = ["src/**"]\nreason = "why"\n',
        '[one_word]\ncontent = ["src/**"]\n',
        '[one_word]\ncontent = "x*"\nreason = "why"\n',
        'one_word = 3\n',
        'broken = [',
      ],
    });
    for (final repo in repos) {
      _git(repo.text, ['init', '-q']);
      if (random.nextBool()) _git(repo.text, ['add', '-A']);
      final url = pick(random, [
        '', '', 'git@github.com:kuhyx/app.git', 'https://x.org/other/app', //
        'https://github.com/kuhyx/cs2-guard',
      ]);
      if (url.isNotEmpty) _git(repo.text, ['remote', 'add', 'origin', url]);
    }
    final real = Platform.environment['REPOS'] ?? '';
    final input = [
      for (final repo in repos) repo.text,
      if (real.isNotEmpty) ...real.split(':'),
    ];
    final theirs = await python(_repos, input);
    for (final (i, repo) in input.indexed) {
      final out = StringBuffer();
      final code = runOneWord(['--repo', repo], out: out);
      expect(
        [code, '$out', oneWordProblems(PythonPath(repo))],
        theirs[i],
        reason: repo,
      );
    }

    // The hook, on files of those repos.
    Object patch() => [
      for (var n = random.nextInt(3); n >= 0; n--)
        {
          'newStart': random.nextInt(4) + 1,
          'lines': [
            for (var n = random.nextInt(5); n >= 0; n--)
              pick(random, ['+a', '-b', ' c', r'\ No newline']),
          ],
        },
    ];
    final events = <Map<String, Object?>>[
      {},
      {'tool_input': 3},
      {'tool_input': <String, Object?>{}},
      {
        'tool_input': {'file_path': 7},
      },
      for (final repo in repos)
        for (final name in _names.toSet())
          {
            'tool_input': {'file_path': '${repo.text}/$name'},
            if (random.nextBool())
              'tool_response': random.nextInt(4) == 0
                  ? 'text'
                  : {'structuredPatch': patch()},
          },
    ];
    final said = await python(_hook, events);
    for (final (i, event) in events.indexed) {
      expect(editFindings(event), said[i], reason: jsonEncode(event));
    }
    expect(said.where((lines) => (lines! as List).isNotEmpty), isNotEmpty);
  });

  test('the hook wakes a session only for a finding', () {
    final root = scratch().path;
    _git(root, ['init', '-q']);
    put(root, 'x.html', '<p>Two words</p>');
    int run(Object? event, StringSink err) =>
        runOneWordHook(utf8.encode(jsonEncode(event)), err);
    final err = StringBuffer();
    expect(run([1], err), 0);
    expect(runOneWordHook(utf8.encode('{'), err), 0);
    expect('$err', isEmpty);
    final event = {
      'tool_input': {'file_path': '$root/x.html'},
    };
    expect(run(event, err), 2);
    expect('$err', startsWith('More than one word:\nx.html:1: Two words\n'));
  });
}
