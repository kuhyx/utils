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
final RegExp _escape = RegExp(r'\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4})');

const Map<String, Object?> _words = {
  'null': null,
  'true': true,
  'false': false,
  'NaN': double.nan,
  'Infinity': double.infinity,
  '-Infinity': double.negativeInfinity,
};

// The signs of JSON as code units.
const _quote = 0x22;
const _comma = 0x2c;
const _minus = 0x2d;
const _zero = 0x30;
const _nine = 0x39;
const _colon = 0x3a;
const _openList = 0x5b;
const _backslash = 0x5c;
const _closeList = 0x5d;
const _openMap = 0x7b;
const _closeMap = 0x7d;

/// Goes over the code units by hand: a pattern for each token made a file of
/// 1 MB take six times as long as Python.
class _Reader {
  _Reader(this._text);

  final String _text;
  int _at = 0;

  Never _fail(String what) => throw FormatException(what, _text, _at);

  /// The code unit here; -1 at the end.
  int get _here => _at < _text.length ? _text.codeUnitAt(_at) : -1;

  void _skip() {
    while (true) {
      if (_here case 0x20 || 0x09 || 0x0a || 0x0d) {
        _at++;
      } else {
        return;
      }
    }
  }

  bool _take(int sign) {
    if (_here != sign) return false;
    _at++;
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
    final here = _here;
    if (here == _quote) return _quoted();
    if (here == _openMap) return _object();
    if (here == _openList) return _array();
    if (here == _minus || here >= _zero && here <= _nine) {
      if (_wholeNumber() case final number?) return number;
    }
    for (final MapEntry(:key, :value) in _words.entries) {
      if (_text.startsWith(key, _at)) {
        _at += key.length;
        return value;
      }
    }
    final match = _number.matchAsPrefix(_text, _at);
    if (match == null) _fail('Expecting value');
    _at = match.end;
    final digits = match[0]!;
    if (match[1] != null || match[2] != null) return double.parse(digits);
    return int.tryParse(digits) ?? BigInt.parse(digits);
  }

  /// A whole number of at most 15 digits; null, and no step, for any other.
  int? _wholeNumber() {
    final start = _here == _minus ? _at + 1 : _at;
    var end = start;
    var number = 0;
    while (end < _text.length) {
      final sign = _text.codeUnitAt(end);
      if (sign < _zero || sign > _nine) {
        // A fraction or an exponent.
        if (sign == 0x2e || sign == 0x45 || sign == 0x65) return null;
        break;
      }
      number = number * 10 + sign - _zero;
      end++;
    }
    final count = end - start;
    if (count == 0 || count > 15) return null;
    if (count > 1 && _text.codeUnitAt(start) == _zero) return null;
    final isNegative = start != _at;
    _at = end;
    return isNegative ? 0 - number : number;
  }

  String _quoted() {
    final start = _at++;
    var hasEscape = false;
    while (true) {
      final here = _here;
      if (here == _quote) break;
      if (here == _backslash) {
        final match = _escape.matchAsPrefix(_text, _at);
        if (match == null) _fail('Bad string');
        hasEscape = true;
        _at = match.end;
      } else if (here < 0x20) {
        _fail('Bad string');
      } else {
        _at++;
      }
    }
    _at++;
    return hasEscape
        ? jsonDecode(_text.substring(start, _at)) as String
        : _text.substring(start + 1, _at - 1);
  }

  List<Object?> _array() {
    _at++;
    final out = <Object?>[];
    _skip();
    if (_take(_closeList)) return out;
    while (true) {
      _skip();
      out.add(_value());
      _skip();
      if (_take(_closeList)) return out;
      if (!_take(_comma)) _fail("Expecting ',' delimiter");
    }
  }

  Map<String, Object?> _object() {
    _at++;
    final out = <String, Object?>{};
    _skip();
    if (_take(_closeMap)) return out;
    while (true) {
      _skip();
      if (_here != _quote) _fail('Expecting a property name');
      final key = _quoted();
      _skip();
      if (!_take(_colon)) _fail("Expecting ':' delimiter");
      _skip();
      out[key] = _value();
      _skip();
      if (_take(_closeMap)) return out;
      if (!_take(_comma)) _fail("Expecting ',' delimiter");
    }
  }
}
