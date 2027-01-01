import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';

/// The folder `plain_docs` of a checkout: word lists, the parser and its venv.
class Home {
  /// The compiled program lives in ~/.cache, so the launcher tells it where
  /// the folder is.
  Home(Map<String, String> environment)
    : path = environment['PLAIN_DOCS_HOME'] ?? '../plain_docs',
      _python = environment['PLAIN_DOCS_PYTHON'];

  /// Where it is.
  final String path;
  final String? _python;

  String get _package => '$path/plain_docs';

  /// The Python with spaCy.
  String get python => _python ?? '$path/.venv/bin/python';

  /// The text of the word list or glossary [name].
  String data(String name) {
    final text = pythonReadText('$_package/data/$name');
    if (text == null) throw FormatException('no $_package/data/$name');
    return text;
  }

  final Map<String, Set<String>> _lists = {};

  /// The words of the list [name].
  Set<String> words(String name) =>
      _lists[name] ??= data(name).split(RegExp(r'\s+')).toSet()..remove('');

  /// Changes with all that can change a verdict: this program, the word lists,
  /// the parser and its models.
  late final String version = _version();

  String _version() {
    final self = File(Platform.resolvedExecutable);
    final built = self.statSync();
    final files = [
      for (final name in ['model.py', 'parse_worker.py']) '$_package/$name',
      for (final file in Directory('$_package/data').listSync()) file.path,
    ]..sort();
    final site = [
      for (final lib in _list('${File(python).parent.parent.path}/lib'))
        for (final entry in _list('$lib/site-packages')) entry.split('/').last,
    ].where(_isModel).toList()..sort();
    return [
      '${self.path} ${built.size} ${built.modified.microsecondsSinceEpoch}',
      for (final file in files) '${file.split('/').last} ${_hashOf(file)}',
      ...site,
    ].join('\x00');
  }

  static Digest _hashOf(String file) =>
      sha256.convert(File(file).readAsBytesSync());

  bool _isModel(String name) =>
      name.endsWith('.dist-info') &&
      (name.startsWith('spacy-') ||
          name.startsWith('en_core_web_lg-') ||
          name.startsWith('pl_core_news_md-'));

  static List<String> _list(String folder) {
    try {
      return [for (final entry in Directory(folder).listSync()) entry.path];
    } on FileSystemException {
      return const [];
    }
  }
}
