/// Runs the checker and its Python twin on the same random repos: docs, repo
/// configs, commits, flags and edits, and wants the same words and exit codes.
///
/// Most cases start the language parser, so `python_twin_<part>_test.dart`
/// share them out: each part is a process of its own.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:plain_docs/plain_docs.dart';
import 'package:test/test.dart';

/// `SEED=n` gives other random cases.
final int _seed = int.parse(Platform.environment['SEED'] ?? '7');
late Random _random;

/// `TWIN_CASES=n` gives more of them.
final int _allCases = int.parse(Platform.environment['TWIN_CASES'] ?? '40');
const _parts = 5;
final int _cases = (_allCases / _parts).ceil();

T _pick<T>(List<T> items) => items[_random.nextInt(items.length)];
bool _maybe(double chance) => _random.nextDouble() < chance;
String _many(int most, String Function() make, [String between = ' ']) =>
    List.generate(_random.nextInt(most) + 1, (_) => make()).join(between);

const _home = '../plain_docs';
final String _python =
    Platform.environment['PLAIN_DOCS_PYTHON'] ?? '$_home/.venv/bin/python';

const _said = [
  'The cat ate the fish.', 'The boat was sold by the old man.', //
  'This app is a tool.', 'These links help you start.', 'You check every flag.',
  'The application crashed the computer.', "It doesn't break the old one's.",
  'The tool reads each line, and drops notes from the shell.',
  'Aplikacja daje dwa sposoby pracy z tą listą.', 'Kot ma rybę.',
  'Ryba została zjedzona przez kota.', 'Polecenie mówi narzędziu, co robić.',
  'Przeprowadzona konsultacja psychologiczna.', 'Ten kod ma dwa pliki.',
];
const _words = [
  'the', 'server', 'cats', 'waits', 'every', 'configuration', 'nie', 'plik', //
  'narzędziami', 'listą', 'Każdy', 'że', 'Straße', 'İstanbul', 'naïve', 'ﬁle',
  'widget', 'gadżet', 'GitHub', "don't", 'don’t', "'tis", 'e.g.', '3', '٣', '²',
  'x_y', '__init__', '日本語', 'é', '😀', 'Bob', 'Bob.', 'I', 'PASS', 'x.md',
];
const _signs = [
  '`code`',
  '`a b',
  '**bold**',
  '__b__',
  '*x*',
  '_it is_',
  '***',
  '[a link](u)', //
  '[ref][r]', '![pic](p.png)', '[', '](', '<b>', '<https://x.pl/a>', '< x',
  'https://x.pl/a.b).', '~/x/y.json', './run.sh', '../a', '/usr/bin', 'a/b.py',
  'v1.2', '|', '--', '—', '“so”', '…', '!', '?', '. ', ' ', '\u2028',
  '\u0085', '\x0b', '\x1c', '\t', r'\|', '&amp;', '#tag', '1)', '*',
];
const _starts = [
  '', '', '', '', '- ', '* ', '+ ', '1. ', '2) ', '  - ', '# ', '### ', //
  '####### ', '#', '> ', '>> - ', '    ', '| ', '|', '- [ ] ', '- [x] ', '.. ',
  ':param x: ', '[r]: ', '\t',
];
const _lines = [
  '', '', '', '---', '===', '~~~', '```', '````', '```sh', '~~~~', '  ```', //
  '|---|:-:|', '-----', '<!--', '-->', '<!-- a cat ate it -->', '***', '^^^^',
  '```inline```', '<details>', '.. code-block:: sh', '::', '"""',
  'run it  # the run starts', 'x = 1 // it was run by me', '-- a note here',
];

String _line() {
  if (_maybe(0.3)) return _pick(_lines);
  final start = _pick(_starts);
  final text = _many(
    _maybe(0.1) ? 25 : 7,
    () => _pick(_maybe(0.4) ? _said : (_maybe(0.6) ? _words : _signs)),
  );
  return '$start$text${start.startsWith('|') ? ' | ${_pick(_words)} |' : ''}';
}

String _doc() =>
    '${_maybe(0.1) ? '---\ntitle: a cat\n---\n' : ''}'
    '${_maybe(0.05) ? '\ufeff' : ''}'
    '${_many(14, _line, _maybe(0.1) ? '\r\n' : '\n')}'
    '${_maybe(0.8) ? '\n' : ''}';

const _names = [
  'README.md', 'docs/guide.md', 'docs/b c.md', 'żółw.md', 'a.MD', 'n.rst', //
  'x.markdown', 'x.mdx', 'CLAUDE.md', 'CLAUDE-x.md', 'AGENTS.md', 'LICENSE.md',
  'fix.prompt.md', 'main.py', 'skills/a/README.md', '.github/prompts/f.md',
  '.github/ISSUE/bug.md', 'build/x.md', 'gen/api.md', 'gen/deep/api.md',
  'sub/repo/README.md', 'Copying.md', '.md', 'a.b.md',
];

// Also odd ones: a name twice, with a map, or one that is a term too.
const _nameLines = [
  'İstanbul: A town.', 'Straße: A road.', 'gadżet: A toy.', 'widget: 1.10', //
  'naïve: {means: So., forms: [server]}', 'widget: A part.', 'x_y: [a, on]',
  'server: 2026-01-02',
];

const _terms =
    'terms:\n  configuration: A set of facts.\n'
    '  gadżet: {forms: [gadżet, Widget], means: Coś małego.}';

String _config() => [
  if (_maybe(0.3)) 'lang: ${_pick(['en', 'pl', 'auto'])}',
  if (_maybe(0.5)) _terms,
  if (_maybe(0.6)) 'names:\n  ${_many(4, () => _pick(_nameLines), '\n  ')}',
  if (_maybe(0.4)) 'avoid:\n  cats: {use: dogs, why: So.}\n  plik: {use: x}',
  if (_maybe(0.4))
    "exclude: ['gen/*', '${_pick(['*.rst', 'docs/?*', 'a.[!b]*', 'n'])}']",
  '# end',
].join('\n');

typedef _Case = ({String folder, List<String> args, Map<String, String> env});

void _git(String folder, List<String> args) {
  final done = Process.runSync('git', [
    '-c',
    'user.name=t',
    '-c',
    'user.email=t@t',
    '-c',
    'commit.gpgsign=false', //
    '-c', 'core.hooksPath=/dev/null', ...args,
  ], workingDirectory: folder);
  if (done.exitCode != 0) throw StateError('git $args: ${done.stderr}');
}

_Case _repo(String folder) {
  void write(String name, String text) => File('$folder/$name')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  final names = ([..._names]..shuffle(_random)).take(7).toList();
  for (final name in names) {
    write(name, _doc());
  }
  if (_maybe(0.6)) write('.plain-docs.yaml', _config());
  if (_maybe(0.2)) write('sub/.plain-docs.yaml', _config());
  final env = <String, String>{};
  if (_maybe(0.8)) {
    _git(folder, ['init', '-q']);
    if (_maybe(0.8)) {
      _git(folder, ['add', '-A']);
      _git(folder, ['commit', '-qm', 'a', '--allow-empty']);
      for (final name in names) {
        if (_maybe(0.3)) continue;
        final lines = File('$folder/$name').readAsStringSync().split('\n');
        for (var i = _random.nextInt(3); i >= 0; i--) {
          final place = _random.nextInt(lines.length + 1);
          _maybe(0.8) || place == lines.length
              ? lines.insert(place, _line())
              : lines.removeAt(place);
        }
        write(name, lines.join('\n'));
      }
      if (_maybe(0.7)) _git(folder, ['add', '-A']);
      if (_maybe(0.3)) write(names.first, _doc());
    }
    if (_maybe(0.2)) {
      env['GIT_DIR'] = '.git';
      if (_maybe(0.5)) env['GIT_WORK_TREE'] = '.';
    }
  }
  if (_maybe(0.2)) Link('$folder/link.md').createSync(names.first);
  final args = [
    ..._pick([
      <String>[],
      ['--show-pass'],
      ['--show-pass'],
      ['--staged'],
      ['--staged'], //
      ['--changed'], ['--chan'], ['--staged', '--show-pass'],
    ]),
    if (_maybe(0.2))
      ..._pick([
        ['--lang', 'en'], ['--lang=pl'], ['--lang', 'auto'], //
      ]),
    ..._pick([
      <String>[], ['.'], ['./'], [folder], ['docs', 'README.md', 'gone.md'], //
      names, names, ['--', ...names], ['./docs/../README.md', 'link.md'],
    ]),
  ];
  return (folder: folder, args: args, env: env);
}

const _driver = '''
import contextlib, io, json, os, sys
from plain_docs import cli, hook
base = dict(os.environ)
answers = []
for case in json.load(sys.stdin):
    os.environ.clear(); os.environ.update(base); os.environ.update(case["env"])
    os.chdir(case["folder"])
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        if case["event"] is None:
            code = cli.main(case["args"])
        else:
            sys.argv = ["hook", *case["args"]]
            sys.stdin = io.StringIO(case["event"])
            code = hook.main()
    answers.append([code, out.getvalue(), err.getvalue()])
print(json.dumps(answers))
''';

/// The tests of one [part]: its share of the cases, from a seed of its own.
void twinTests(int part) {
  _random = Random(_seed * _parts + part);
  final skip = File(_python).existsSync()
      ? null
      : 'plain_docs/install.sh has not run here';
  final start = Directory.current.path;
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('plain_docs_twin'));
  tearDown(() {
    Directory.current = start;
    temp.deleteSync(recursive: true);
  });

  Future<void> compare(
    List<({_Case run, String? event})> cases, {
    required bool twice,
  }) async {
    final home = Directory(_home).absolute.path;
    final python = File(_python).absolute.path;
    final asked = [
      for (final (:run, :event) in cases)
        {
          'folder': run.folder, 'args': run.args, 'env': run.env, //
          'event': event,
        },
    ];
    final twin = await Process.start(
      python,
      ['-c', _driver],
      environment: {'PYTHONPATH': home, 'XDG_CACHE_HOME': '${temp.path}/py'},
    );
    twin.stdin.write(jsonEncode([...asked, if (twice) ...asked]));
    await twin.stdin.close();
    final [said, errors] = await Future.wait([
      twin.stdout.transform(utf8.decoder).join(),
      twin.stderr.transform(utf8.decoder).join(),
    ]);
    expect(await twin.exitCode, 0, reason: errors);
    final answers = jsonDecode(said) as List;
    for (final (index, answer) in answers.indexed) {
      final (:run, :event) = cases[index % cases.length];
      Directory.current = run.folder;
      final (out, err) = (StringBuffer(), StringBuffer());
      final environment = {
        ...Platform.environment,
        'PLAIN_DOCS_HOME': home,
        'PLAIN_DOCS_PYTHON': python,
        'XDG_CACHE_HOME': '${temp.path}/dart',
        ...run.env,
      };
      final code = event == null
          ? await runPlainDocs(
              run.args,
              environment,
              out: out.writeln,
              err: err.writeln,
            )
          : await runHook(
              event,
              environment,
              rewake: run.args.contains('--rewake'),
              out: out.writeln,
              err: err.writeln,
            );
      Directory.current = start;
      expect(
        [code, '$out', '$err'],
        answer,
        reason: 'case $index: ${run.args} ${run.env} in ${run.folder}',
      );
    }
  }

  test('the command says the same, also with what passed before', () async {
    await compare([
      for (var i = 0; i < _cases; i++)
        (
          run: _repo((Directory('${temp.path}/r$i')..createSync()).path),
          event: null,
        ),
    ], twice: true);
  }, skip: skip);

  test('the hook says the same', () async {
    final cases = <({_Case run, String? event})>[];
    for (var i = 0; i < _cases; i++) {
      final folder = (Directory('${temp.path}/r$i')..createSync()).path;
      final made = _repo(folder);
      final name = _pick([..._names, 'README.md', 'README.md']);
      cases.add((
        run: (
          folder: folder,
          args: [if (_maybe(0.6)) '--rewake'],
          env: made.env,
        ),
        event: jsonEncode({
          'tool_name': _pick(['Write', 'Edit', 'MultiEdit', 'Read']),
          'tool_input': {
            _maybe(0.95) ? 'file_path' : 'path': _maybe(0.9)
                ? '$folder/$name'
                : name,
          },
        }),
      ));
    }
    await compare(cases, twice: false);
  }, skip: skip);
}
