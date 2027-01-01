import 'dart:io';

import 'package:plain_docs/src/home.dart';
import 'package:python_compat/python_compat.dart';
import 'package:python_config/python_config.dart';

const String _configName = '.plain-docs.yaml';

/// The end that cases and verb forms change in Polish.
final RegExp polishEnding = RegExp(r'(?:ać|ić|yć|eć|ąć|ć|[aąeęioóuy])+$');
const int _shortestStem = 4;
const int _longestTail = 4;

typedef _Term = ({String sense, Set<String> forms});

/// The words that one language allows on top of its list, each with one sense.
class Glossary {
  /// An empty one.
  Glossary();

  /// Reads the `terms`, `names` and `avoid` of a glossary or a repo config.
  factory Glossary.of(Object? raw) {
    final glossary = Glossary();
    final fields = _map(raw, 'the file');
    void add(String word, String sense, List<Object?> forms) {
      final all = {word, ...forms.map(pythonTextOf)};
      glossary._add(word, (
        sense: sense,
        forms: {for (final form in all) form.toLowerCase()},
      ));
    }

    _map(fields['terms'], 'terms').forEach((key, entry) {
      final word = pythonTextOf(key);
      if (entry is String) return add(word, entry, const []);
      final {'means': sense, 'forms': forms} = {
        'means': null,
        'forms': null,
        ..._map(entry, word),
      };
      if (sense == null) throw FormatException('$word has no "means"');
      add(word, pythonTextOf(sense), forms is List ? forms : const []);
    });
    _map(fields['names'], 'names').forEach((key, sense) {
      add(pythonTextOf(key), pythonTextOf(sense), const []);
    });
    _map(fields['avoid'], 'avoid').forEach((key, entry) {
      final use = _map(entry, pythonTextOf(key))['use'] ?? '';
      glossary._avoid[pythonTextOf(key).toLowerCase()] = pythonTextOf(use);
    });
    return glossary;
  }

  /// The one that ships with the tool.
  factory Glossary.builtin(Home home, String lang) =>
      Glossary.of(pythonYamlDecode(home.data('glossary_$lang.yaml')));

  /// What each term and name means.
  Map<String, String> get senses =>
      _terms.map((word, term) => MapEntry(word, term.sense));
  final Map<String, _Term> _terms = {};
  final Set<String> _forms = {};
  final Map<String, String> _avoid = {};

  void _add(String word, _Term term) {
    _terms[word] = term;
    _forms.addAll(term.forms);
  }

  /// Whether one of [candidates] is a form of a term.
  bool has(Iterable<String> candidates) =>
      candidates.any((word) => _forms.contains(word.toLowerCase()));

  /// Whether [word] is a Polish case of a term, as `narzędziu` of `narzędzie`.
  bool hasStemOf(String word) => _forms.any((form) {
    final stem = form.replaceFirst(polishEnding, '');
    return stem.length >= _shortestStem &&
        word.startsWith(stem) &&
        word.length - stem.length <= _longestTail;
  });

  /// The word to use in place of [word], or null.
  String? insteadOf(String word) => _avoid[word.toLowerCase()];

  /// Both in one; [other] goes first where they differ. A word that one of them
  /// has twice, as a term and a name, brings only the forms of the last.
  Glossary merge(Glossary other) {
    final merged = Glossary();
    for (final source in [this, other]) {
      source._terms.forEach(merged._add);
      merged._avoid.addAll(source._avoid);
    }
    return merged;
  }
}

Map<Object?, Object?> _map(Object? value, String name) => switch (value) {
  null || '' || false || 0 || [] => const {},
  final Map<Object?, Object?> map => map,
  _ => throw FormatException('$name is no map'),
};

/// The nearest repo config at or above the file [path], but not above its repo.
PythonPath? configOf(PythonPath path) {
  var folder = path.parent;
  while (true) {
    final config = folder / _configName;
    if (FileSystemEntity.isFileSync(config.text)) return config;
    final git = FileSystemEntity.typeSync((folder / '.git').text);
    if (git != FileSystemEntityType.notFound) return null;
    if (folder.text == folder.parent.text) return null;
    folder = folder.parent;
  }
}

/// What a repo sets for itself.
class RepoConfig {
  RepoConfig._(this.root, this.text, Map<Object?, Object?> raw)
    : lang = raw.containsKey('lang') ? pythonTextOf(raw['lang']) : 'auto',
      exclude = switch (raw['exclude']) {
        final List<Object?> globs => [for (final g in globs) pythonTextOf(g)],
        _ => const [],
      },
      _shared = Glossary.of(raw),
      _raw = raw;

  /// The config that holds for the doc [path], which has no links in it.
  factory RepoConfig.of(PythonPath path) {
    final file = configOf(path);
    if (file == null) return RepoConfig._(null, '', const {});
    return _known[file.text] ??= _read(file);
  }

  static RepoConfig _read(PythonPath file) {
    final text = pythonReadText(file.text);
    if (text == null) throw FormatException('${file.text} is no UTF-8 text');
    try {
      final raw = _map(pythonYamlDecode(text), 'the file');
      return RepoConfig._(file.parent, text, raw);
    } on FormatException catch (e) {
      throw FormatException('${file.text}: ${e.message}');
    }
  }

  static final Map<String, RepoConfig> _known = {};

  /// The folder with the config.
  final PythonPath? root;

  /// All of the config.
  final String text;

  /// `en`, `pl` or `auto`.
  final String lang;

  /// Globs of docs that are not checked, from [root].
  final List<String> exclude;
  final Glossary _shared;
  final Map<Object?, Object?> _raw;

  /// The words that the repo adds in [lang].
  Glossary extra(String lang) =>
      _shared.merge(Glossary.of(_map(_raw[lang], lang)));
}
