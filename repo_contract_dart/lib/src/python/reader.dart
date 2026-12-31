import 'package:repo_contract/src/python/node.dart';
import 'package:repo_contract/src/python/tokens.dart';

/// Steps through the words of a source.
class PyReader {
  /// Starts at the first of [tokens].
  PyReader(List<PyToken> tokens) : _tokens = tokens;

  final List<PyToken> _tokens;

  /// The index of the next word.
  int at = 0;

  /// The next word.
  PyToken get token => _tokens[at];

  /// The word after the next.
  PyToken get following => _tokens[at + 1 < _tokens.length ? at + 1 : at];

  /// The line of the next word.
  int get line => token.line;

  /// Throws a [PySyntaxError] at the next word.
  Never fail([String why = 'invalid syntax']) => throw PySyntaxError(why, line);

  /// Steps over the next word.
  PyToken next() => _tokens[at++];

  /// Whether the next word is this sign or keyword.
  bool sees(String text) => _is(token, text);

  static bool _is(PyToken token, String text) =>
      (token.kind == PyKind.op || token.kind == PyKind.keyword) &&
      token.text == text;

  /// Whether the word after the next is this sign or keyword.
  bool seesNext(String text) => _is(following, text);

  /// Whether the next word is one of these signs or keywords.
  bool seesAny(Set<String> texts) =>
      (token.kind == PyKind.op || token.kind == PyKind.keyword) &&
      texts.contains(token.text);

  /// Steps over [text] if it is next.
  bool takes(String text) {
    if (!sees(text)) return false;
    at++;
    return true;
  }

  /// Steps over [text], which must be next.
  void need(String text) {
    if (!takes(text)) fail("expected '$text'");
  }

  /// Whether the next word is a name, and [text] if that is given.
  bool seesName([String? text]) =>
      token.kind == PyKind.name && (text == null || token.text == text);

  /// Steps over a name, which must be next.
  String name() => seesName() ? next().text : fail('expected a name');

  /// Steps over a word of this [kind] if it is next.
  bool takesKind(PyKind kind) {
    if (token.kind != kind) return false;
    at++;
    return true;
  }

  /// Steps over a word of this [kind], which must be next.
  void needKind(PyKind kind) {
    if (!takesKind(kind)) fail('expected ${kind.name}');
  }

  /// What [read] gives, or null with nothing read when it finds no such thing.
  T? attempt<T extends Object>(T Function() read) {
    final start = at;
    try {
      return read();
    } on PySyntaxError {
      at = start;
      return null;
    }
  }
}
