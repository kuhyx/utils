import 'dart:convert';
import 'dart:io';

import 'package:plain_docs/src/extract.dart';
import 'package:plain_docs/src/glossary.dart';
import 'package:plain_docs/src/home.dart';
import 'package:plain_docs/src/parse.dart';
import 'package:plain_docs/src/passed.dart';
import 'package:plain_docs/src/rules.dart';
import 'package:plain_docs/src/scope.dart';
import 'package:python_compat/python_compat.dart';

/// Which lines of a file count: all, or those that a commit or an edit adds.
enum Mode {
  /// Each line.
  all,

  /// What the index adds.
  staged,

  /// What the file adds.
  changed,
}

final RegExp _newline = RegExp(r'\r\n?');
final RegExp _lastSpace = pythonRegExp(r'\s*$');

/// One unit of a file with its verdict.
class Finding {
  Finding._(this._path, this._unit, this._verdict);

  final PythonPath _path;
  final Unit _unit;
  final Verdict _verdict;

  late final List<String> _broken = _verdict.broken(label: _isLabel);

  /// A cell of a table that is no full sentence.
  bool get _isLabel =>
      _unit.kind == 'table cell' &&
      !RegExp(r'[.!?]$').hasMatch(_unit.text.replaceFirst(_lastSpace, ''));

  /// Whether it breaks a rule.
  bool get fails => _broken.isNotEmpty;

  /// The line of the report.
  @override
  String toString() {
    final place = '$_path:${_unit.line}:';
    if (!fails) return '$place ok   ${_unit.text}';
    final words = [
      for (final (:word, :use) in _verdict.badWords)
        // The last hint for a word counts for all of its places.
        if (_useOf(word) ?? use case final use?) '$word (use: $use)' else word,
    ];
    return '$place [${'${_verdict.words}'.padLeft(2)}] ${_unit.text}   <- '
        '${_broken.join(', ').toUpperCase()}'
        '${words.isEmpty ? '' : '  words: ${words.join(', ')}'}';
  }

  String? _useOf(String word) => _verdict.badWords
      .where((bad) => bad.word == word && bad.use != null)
      .lastOrNull
      ?.use;
}

/// Checks files by the four rules.
class Checker {
  /// With the variables of the process.
  Checker(this.environment) : home = Home(environment), git = Git(environment);

  late final Parser _parser = Parser(home);

  /// The variables.
  final Map<String, String> environment;

  /// The word lists and the parser.
  final Home home;

  /// Tells what is new.
  final Git git;

  late final Map<String, Glossary> _builtin = {
    for (final lang in ['en', 'pl']) lang: Glossary.builtin(home, lang),
  };

  List<Unit> _unitsOf(PythonPath path) {
    final bytes = File(path.text).readAsBytesSync();
    final marked =
        bytes.length > 2 &&
        bytes[0] == 0xef &&
        bytes[1] == 0xbb &&
        bytes[2] == 0xbf;
    final text = utf8.decode(bytes, allowMalformed: true);
    return unitsOf('${marked ? '\ufeff' : ''}$text'.replaceAll(_newline, '\n'));
  }

  Future<List<Finding>> _judge(
    PythonPath path,
    List<Unit> units,
    RepoConfig config,
    String lang,
  ) async {
    final rules = Rules(home, _parser, {
      for (final MapEntry(:key, :value) in _builtin.entries)
        key: value.merge(config.extra(key)),
    });
    final verdicts = await rules.check([
      for (final unit in units) unit.text,
    ], lang == 'auto' ? config.lang : lang);
    return [
      for (final (index, unit) in units.indexed)
        Finding._(path, unit, verdicts[index]),
    ];
  }

  /// Ends the parser.
  Future<void> close() => _parser.close();

  /// All units of the file [path] with their verdicts.
  Future<List<Finding>> all(PythonPath path, String lang) =>
      _judge(path, _unitsOf(path), RepoConfig.of(realPathOf(path)), lang);

  /// How many units of [path] count, and those that fail.
  Future<({int checked, List<Finding> failures})> failures(
    PythonPath path,
    String lang,
    Mode mode,
  ) async {
    final lines = mode == Mode.all
        ? null
        : git.addedLines(path, staged: mode == Mode.staged);
    if (lines != null && lines.isEmpty) {
      return (checked: 0, failures: const <Finding>[]);
    }
    final units = [
      for (final unit in _unitsOf(path))
        if (lines == null || unit.touches(lines)) unit,
    ];
    final config = RepoConfig.of(realPathOf(path));
    final passed = Passed(environment, [home.version, lang, config.text]);
    final fresh = [
      for (final unit in units)
        if (!passed.has(unit)) unit,
    ];
    if (fresh.isEmpty) {
      return (checked: units.length, failures: const <Finding>[]);
    }
    final found = await _judge(path, fresh, config, lang);
    passed.add([
      for (final finding in found)
        if (!finding.fails) finding._unit,
    ]);
    return (
      checked: units.length,
      failures: [...found.where((finding) => finding.fails)],
    );
  }
}
