/// Runs the Python twin on the same random code and pages, for as long as it
/// exists.
@TestOn('linux')
library;

import 'package:repo_contract/src/one_word_code.dart';
import 'package:repo_contract/src/one_word_count.dart';
import 'package:repo_contract/src/one_word_markup.dart';
import 'package:test/test.dart';

import 'twin.dart';

const String _strings = '''
import ast, json, sys
from pathlib import Path
for name in json.load(sys.stdin):
    tree = ast.parse(Path(name).read_text())
    print(json.dumps([n.value for n in ast.walk(tree)
      if isinstance(n, ast.Constant) and isinstance(n.value, str) and n.value]))
''';
const String _driver = '''
import json, sys
from repo_contract.one_word_code import shown
from repo_contract.one_word_count import words, too_long
from repo_contract.one_word_markup import android, markup, scene, shell, word_list
for src in json.load(sys.stdin):
    print(json.dumps([list(shown(src, ui=True)), list(shown(src, ui=False)),
      list(shown(src, ui=False, hashes=True)),
      list(shown(src, ui=False, page=markup)), list(markup(src)),
      list(android(src)), list(scene(src)), list(shell(src)),
      list(word_list(src)), words(src),
      too_long(src, frozenset(["Cs Coach", "Todo"]))]))
''';
const List<String> _own = [
  'tooltip: a ? "one two" : "three four",', "Text('Cs Coach ' 'go on')", //
  r"text: 'a ${b('x y')} {c} $d e'", '"""long text here"""', r"r'raw \ text'",
  "log.info({'a': 'some words here'})", "title: ['a b', ('c d', 'e f')],",
  r'el.innerHTML = `<b title="x y">${n ? "a b" : `<i>c d</i>`}</b> e f`;',
  '# note\n', '// note\n', '/* a\n b */', '{"a": {"b": "two words"}}',
  r'{"title": "Zażółć \"gęślą\" jaźń", "@title": "a b", "l": ["c d"]}',
  r'text = "Press \"start\" now"', 'notify-send -u low "Two words" \'\$x y\'',
  '<string name="a">Two {x} words</string>', 'android:text="Two words"',
  '<span>Ab cd</span> <span class="badge">ef gh</span>',
  '<span>Ab</span> <span><i class="dot is-info"></i> ef</span>',
  '5 kg of p/a_th &nbsp;',
  'switch (x) { case 1 => "a b" }', 'when(x) { 1 -> "a b" "c d" }', r'\',
];

void main() {
  test('texts are found alike', () async {
    final random = seeded();
    final found = await python(_strings, [
      '../repo_contract/tests/test_one_word.py',
    ]);
    final samples = [...(found.single! as List).cast<String>(), ..._own];
    final input = [
      ...samples,
      for (var i = 0; i < cases(5000); i++)
        [
          for (var n = random.nextInt(4); n >= 0; n--)
            mutated(random, samples, extra: ['\n', '"', "'", '(', ')', r'\']),
        ].join(random.nextBool() ? '\n' : ' '),
    ];
    final theirs = await python(_driver, input);
    List<Object> rows(List<Shown> texts) => [
      for (final (:line, :text) in texts) [line, text],
    ];
    for (final (i, src) in input.indexed) {
      final mine = [
        rows(shownIn(src, ui: true)),
        rows(shownIn(src, ui: false)),
        rows(shownIn(src, ui: false, hashes: true)),
        rows(shownIn(src, ui: false, page: markupTexts)),
        rows(markupTexts(src)),
        rows(androidTexts(src)),
        rows(sceneTexts(src)),
        rows(shellTexts(src)),
        rows(wordListTexts(src)),
        wordsOf(src),
        tooLong(src, {'Cs Coach', 'Todo'}),
      ];
      expect(mine, theirs[i], reason: src);
    }
  });
}
