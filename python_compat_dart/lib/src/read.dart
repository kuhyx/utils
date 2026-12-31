import 'dart:convert';

/// Reads UTF-8 [bytes] as `json.loads(path.read_text(encoding="utf-8"))` does.
///
/// Throws a [FormatException] for bad UTF-8, a byte order mark or bad JSON.
Object? pythonJsonDecodeBytes(List<int> bytes) {
  // The decoder drops a byte order mark without a word; Python refuses it.
  if (bytes case [0xef, 0xbb, 0xbf, ...]) {
    throw const FormatException('it starts with a byte order mark');
  }
  return pythonJsonDecode(utf8.decode(bytes));
}

/// Reads [text] as Python's `json.loads` does.
///
/// Whole numbers are `int`, or `BigInt` past 64 bits; `NaN`, `Infinity` and
/// `-Infinity` are numbers. The last of two equal keys wins.
Object? pythonJsonDecode(String text) => _Reader(text).document();

final RegExp _number = RegExp(
  r'-?(?:0|[1-9][0-9]*)(\.[0-9]+)?([eE][-+]?[0-9]+)?',
);
final RegExp _space = RegExp(r'[ \t\n\r]*');
// Bounded runs: one pattern over a whole string overflows on megabytes.
final RegExp _plain = RegExp(r'[^"\\\x00-\x1f]{1,4096}');
final RegExp _escape = RegExp(r'\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4})');

const Map<String, Object?> _words = {
  'null': null,
  'true': true,
  'false': false,
  'NaN': double.nan,
  'Infinity': double.infinity,
  '-Infinity': double.negativeInfinity,
};

class _Reader {
  _Reader(this._text);

  final String _text;
  int _at = 0;

  Never _fail(String what) => throw FormatException(what, _text, _at);

  void _skip() => _at = _space.matchAsPrefix(_text, _at)!.end;

  bool _take(String token) {
    if (!_text.startsWith(token, _at)) return false;
    _at += token.length;
    return true;
  }

  Object? document() {
    _skip();
    final value = _value();
    _skip();
    if (_at != _text.length) _fail('Extra data');
    return value;
  }

  Object? _value() {
    if (_take('{')) return _object();
    if (_take('[')) return _array();
    if (_text.startsWith('"', _at)) return _quoted();
    for (final MapEntry(:key, :value) in _words.entries) {
      if (_take(key)) return value;
    }
    final match = _number.matchAsPrefix(_text, _at);
    if (match == null) _fail('Expecting value');
    _at = match.end;
    final digits = match[0]!;
    if (match[1] != null || match[2] != null) return double.parse(digits);
    return int.tryParse(digits) ?? BigInt.parse(digits);
  }

  String _quoted() {
    final start = _at++;
    while (!_take('"')) {
      final match =
          _plain.matchAsPrefix(_text, _at) ?? _escape.matchAsPrefix(_text, _at);
      if (match == null) _fail('Bad string');
      _at = match.end;
    }
    return jsonDecode(_text.substring(start, _at)) as String;
  }

  List<Object?> _array() {
    final out = <Object?>[];
    _skip();
    if (_take(']')) return out;
    while (true) {
      _skip();
      out.add(_value());
      _skip();
      if (_take(']')) return out;
      if (!_take(',')) _fail("Expecting ',' delimiter");
    }
  }

  Map<String, Object?> _object() {
    final out = <String, Object?>{};
    _skip();
    if (_take('}')) return out;
    while (true) {
      _skip();
      if (!_text.startsWith('"', _at)) _fail('Expecting a property name');
      final key = _quoted();
      _skip();
      if (!_take(':')) _fail("Expecting ':' delimiter");
      _skip();
      out[key] = _value();
      _skip();
      if (_take('}')) return out;
      if (!_take(',')) _fail("Expecting ',' delimiter");
    }
  }
}
