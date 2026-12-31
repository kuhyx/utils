import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:python_config/python_config.dart';
import 'package:repo_contract/src/cli.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/fnmatch.dart';
import 'package:repo_contract/src/git.dart';
import 'package:repo_contract/src/one_word_code.dart';
import 'package:repo_contract/src/one_word_count.dart';
import 'package:repo_contract/src/one_word_markup.dart';
import 'package:repo_contract/src/one_word_python.dart';
import 'package:repo_contract/src/repo_config.dart';
import 'package:repo_contract/src/text_split.dart';

const int _most = 12;
const String _rule =
    'at most one word per thing (utils/repo_contract/README.md, '
    '"Apps use one word")';

/// The files the rule reads.
const List<String> oneWordSuffixes = [
  '.dart', '.kt', '.java', '.py', '.gd', '.lua', '.luau', '.ts', '.js', //
  '.mjs', '.tsx', '.jsx', '.vue', '.svelte', '.astro', '.html', '.xml',
  '.arb', '.json', '.tscn', '.sh',
];

/// Nobody opens these (put away, saved pages, another program's own), or they
/// are parts of a friend's Roblox game.
const Set<String> _notApps = {
  'archive', 'become-a-car', 'car-body', 'cs2-guard', 'mkidn-granty', //
};
final RegExp _skip = pythonRegExp(
  r'(?:^|/)(?:\.[^/]*|node_modules|site-packages|vendor|third_party|venv'
  '|build|dist|release|releases|coverage|audit|tests?|integration_test'
  '|test_driver|testing|e2e|fixtures|__tests__|__mocks__|addons|pdfjs|docs?'
  '|scripts|tool|tools|migrations|generated|gen'
  r'|\w+-explanations?|explanations?)/'
  r'|(?:^|/)(?:test_[^/]*|conftest'
  r'|[^/]*[._](?:test|spec|config|d|min|g|freezed|mocks|gr))\.\w+$'
  r'|(?:^|/)(?:app_localizations\w*|firebase_options|generated_\w+)\.dart$'
  '|(?:^|/)(?:debug|profile)/',
);
final RegExp _flutter = pythonRegExp(
  'package:(?:flutter/(?:material|widgets|cupertino)'
  '|(?:material|cupertino)_ui/|design_system/)|^part of ',
  multiLine: true,
);

/// `spoken` is the text of a screen reader and may be long; painted, it is a
/// text like any other.
final RegExp _spokenShown = pythonRegExp(
  r'\b(?:(?:word|tooltip|message|title|text)\s*:|Text\()'
  r'\s*(?:\w+\.)*spoken\b',
);
final RegExp _locale = pythonRegExp(
  r'(?:^|/)(?:i18n|locales?|l10n|lang|translations?|messages)(?:/|\.)|\.arb$',
);
final RegExp _front = pythonRegExp(r'(---\n.*?\n---)', dotAll: true);
final RegExp _script = pythonRegExp(
  r'<script\b(?![^>]*\b(?:ld\+json|src=))[^>]*>(.*?)</script>',
  dotAll: true,
  ignoreCase: true,
);
final RegExp _label = pythonRegExp(
  '(?:<string name="app_name">|android:label="(?!@))([^<"]+)',
);

/// The painted literals of each script in a page. After its text a match has
/// [tail] more characters.
Iterable<Shown> _within(String src, RegExp pattern, int tail) sync* {
  for (final hit in pattern.allMatches(src)) {
    final text = hit[1]!;
    final up = newlines(src, 0, hit.end - tail - text.length);
    for (final found in shownIn(text, ui: false, page: markupTexts)) {
      yield (line: up + found.line, text: found.text);
    }
  }
}

/// Every text the file [name] puts on a screen.
Iterable<Shown> screenTexts(String name, String src) sync* {
  switch (PythonPath(name).suffix) {
    case '.dart':
      yield* shownIn(src, ui: _flutter.hasMatch(src));
      for (final hit in _spokenShown.allMatches(src)) {
        final why = '`${hit[0]}` paints a text for a screen reader';
        yield (line: newlines(src, 0, hit.start) + 1, text: why);
      }
    case '.kt' || '.java':
      yield* shownIn(src, ui: src.contains('androidx.compose'));
    case '.py':
      yield* pythonTexts(src, markupTexts);
    case '.gd':
      yield* shownIn(src, ui: false, hashes: true);
    case '.lua' || '.luau':
      yield* shownIn(src, ui: false);
    case '.ts' || '.js' || '.mjs':
      yield* shownIn(src, ui: false, page: markupTexts);
    case '.tsx' || '.jsx':
      yield* markupTexts(src);
      yield* shownIn(src, ui: false);
    case '.html' || '.vue' || '.svelte':
      yield* markupTexts(src);
      yield* _within(src, _script, '</script>'.length);
    case '.astro':
      yield* markupTexts(src);
      yield* _within(src, _script, '</script>'.length);
      yield* _within(src, _front, 0);
    case '.xml' when '/$name'.contains('/res/'):
      yield* androidTexts(src);
    case '.arb' || '.json' when _locale.hasMatch(name):
      yield* wordListTexts(src);
    case '.tscn':
      yield* sceneTexts(src);
    case '.sh':
      yield* shellTexts(src);
  }
}

/// The `[one_word]` table of the settings of [repo].
Map<String, Object?> oneWordTable(PythonPath repo) {
  try {
    final table = pythonTomlDecode(readText(repo / configName))['one_word'];
    return table is Map<String, Object?> ? table : const {};
  } on FormatException {
    return const {};
  }
}

/// `if value:` in Python.
bool _isSet(Object? value) => switch (value) {
  null || false || 0 || '' => false,
  final double number => number != 0,
  final List<Object?> list => list.isNotEmpty,
  final Map<Object?, Object?> map => map.isNotEmpty,
  _ => true,
};

/// What `for item in value` gives in Python: a text gives its characters.
Iterable<Object?> _items(Object? value) => switch (value) {
  final Iterable<Object?> list => list,
  final String text => text.runes.map(String.fromCharCode),
  final Map<Object?, Object?> map => map.keys,
  _ => const [],
};

/// The apps' own names: from the settings and the Android label.
Set<String> ownNames(
  PythonPath repo,
  Map<String, Object?> table,
  List<String> tracked,
) => {
  for (final name in _items(table['names'])) pythonStrOf(name),
  for (final name in tracked)
    if (name.endsWith('res/values/strings.xml') ||
        name.endsWith('main/AndroidManifest.xml'))
      for (final hit in _label.allMatches(readText(repo / name)))
        pythonStrip(hit[1]!),
}..remove('');

/// Tracked and new files, as git names them.
List<String> gitFiles(PythonPath repo) =>
    gitOutput(repo, [
        'ls-files', '-z', '--cached', '--others', '--exclude-standard', //
      ]).split('\x00').where((name) => name.isNotEmpty).toSet().toList()
      ..sort(compareByCodePoint);

/// Does the rule read this file?
bool isJudged(String name, Map<String, Object?> table) {
  if (!oneWordSuffixes.any(name.endsWith) || _skip.hasMatch(name)) return false;
  return !(_isSet(table['reason']) &&
      _items(table['content']).any((glob) => fnmatch(name, pythonStrOf(glob))));
}

/// The texts of one file that say more than one word.
List<Shown> judge(String name, String src, Set<String> own) =>
    screenTexts(
      name,
      src,
    ).where((hit) => tooLong(hit.text, own)).toSet().toList()..sort(
      (a, b) => a.line != b.line
          ? a.line - b.line
          : compareByCodePoint(a.text, b.text),
    );

String _git(PythonPath repo, List<String> words) {
  try {
    return pythonStrip(gitOutput(repo, words));
  } on ProcessException {
    return '';
  }
}

/// Where the repo comes from; empty when it lives on this PC only.
String originOf(PythonPath repo) => _git(repo, ['remote', 'get-url', 'origin']);

/// False for a repo of someone else, and for the few with nothing of kuhy's
/// own to look at.
bool isApp(PythonPath repo) {
  final url = originOf(repo);
  if (url.isNotEmpty && !url.contains('kuhyx/')) return false;
  // The folder of the main checkout, when the repo lives on this PC only.
  final long = url.isNotEmpty
      ? url
      : _git(repo, ['worktree', 'list', '--porcelain']).split('\n').first;
  final name = long.endsWith('.git')
      ? long.substring(0, long.length - 4)
      : long;
  return !_notApps.contains(name.substring(name.lastIndexOf('/') + 1));
}

/// The file and the text, for each text over one word.
List<(String, Shown)> overOneWord(
  PythonPath repo, [
  List<String> only = const [],
]) {
  if (!isApp(repo)) return const [];
  final (table, tracked) = (oneWordTable(repo), gitFiles(repo));
  final own = ownNames(repo, table, tracked);
  return [
    for (final name in only.isEmpty ? tracked : only)
      if (isJudged(name, table))
        for (final hit in judge(name, readText(repo / name), own)) (name, hit),
  ];
}

/// One finding on one line.
String sayShown(String name, Shown hit) {
  final text = pythonSplit(hit.text.replaceAll(hole, '…')).join(' ');
  final short = text.runes.length > 80
      ? '${String.fromCharCodes(text.runes.take(77))}...'
      : text;
  return '$name:${hit.line}: $short';
}

/// What the repo contract reports; empty when each thing has at most one word.
List<String> oneWordProblems(PythonPath repo) {
  final table = oneWordTable(repo);
  if (_isSet(table['content']) && !_isSet(table['reason'])) {
    return ['repo-contract.toml [one_word]: `content` needs a `reason`'];
  }
  final found = overOneWord(repo);
  return [
    for (final (name, hit) in found.take(_most))
      'one word: ${sayShown(name, hit)} ($_rule)',
    if (found.length > _most) 'one word: ${found.length - _most} more',
  ];
}

const Command _command = Command(
  'one_word',
  'Prints each text of an app that has more than one word.',
  options: {'--repo': 'the repo; the current folder by default'},
  rest: 'FILE...',
  most: -1,
);

/// The command: 0 clean, 1 texts found and printed, 2 not a repo.
int runOneWord(List<String> args, {StringSink? out, StringSink? err}) {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  final (given, code) = _command.read(args, say, warn);
  if (given == null) return code;
  final repo = fullPath(given.values['--repo']);
  if (!pathExists(repo / '.git')) {
    warn.writeln('one-word: $repo is not a git repo');
    return 2;
  }
  final found = overOneWord(repo, given.rest);
  for (final (name, hit) in found) {
    say.writeln(sayShown(name, hit));
  }
  return found.isEmpty ? 0 : 1;
}
