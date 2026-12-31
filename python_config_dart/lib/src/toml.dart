import 'package:python_compat/python_compat.dart';
import 'package:python_config/src/moment.dart';

/// Python's `tomllib.loads` (3.15, so TOML 1.1).
///
/// Whole numbers past 64 bits are a [BigInt], dates and times a
/// [PythonMoment]. Throws a [FormatException] for what is no TOML.
Map<String, Object?> pythonTomlDecode(String text) =>
    _Toml(text.replaceAll('\r\n', '\n')).document();

typedef _Table = Map<String, Object?>;

const String _clock = r'([01]\d|2[0-3]):([0-5]\d)(?::([0-5]\d)(?:\.(\d+))?)?';
final RegExp _space = RegExp(r'[ \t]*');

final RegExp _bare = RegExp('[A-Za-z0-9_-]+');
final RegExp _comment = RegExp(r'#[^\x00-\x08\x0a-\x1f\x7f]*');
final RegExp _gap = RegExp(r'(?:[ \t\n]|#[^\x00-\x08\x0a-\x1f\x7f]*(?=\n|$))*');
final RegExp _literal = RegExp(r"'([^'\x00-\x08\x0a-\x1f\x7f]*)'");
final RegExp _longLiteral = RegExp(
  r"'''\n?((?:(?!''')[^\x00-\x08\x0b-\x1f\x7f])*)'''('{0,2})",
);
final RegExp _plain = RegExp(r'[^"\\\x00-\x08\x0a-\x1f\x7f]+');
final RegExp _escape = RegExp(
  r'\\(?:([btnfre"\\])|x([\da-fA-F]{2})|u([\da-fA-F]{4})|U([\da-fA-F]{8}))',
);
final RegExp _fold = RegExp(r'\\[ \t]*\n[ \t\n]*');
final RegExp _date = RegExp(
  r'(\d{4})-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])(?:[Tt ]'
  '$_clock'
  r'(?:([Zz])|([+-])([01]\d|2[0-3]):([0-5]\d))?)?',
);
final RegExp _time = RegExp(_clock);
final RegExp _based = RegExp(
  '0(?:x([0-9A-Fa-f](?:_?[0-9A-Fa-f])*)|b([01](?:_?[01])*)'
  '|o([0-7](?:_?[0-7])*))',
);
final RegExp _number = RegExp(
  r'[+-]?(?:0|[1-9](?:_?\d)*)((?:\.\d(?:_?\d)*)?(?:[eE][+-]?\d(?:_?\d)*)?)',
);
final RegExp _odd = RegExp('([+-]?)(inf|nan)');

const Map<String, String> _escapes = {
  'b': '\b', 't': '\t', 'n': '\n', 'f': '\f', 'r': '\r', 'e': '\x1b', //
  '"': '"', r'\': r'\',
};

/// What may still be done with one name: tomllib's `Flags`.
class _Mark {
  final Map<String, _Mark> inner = {};
  bool declared = false;
  bool frozen = false;

  _Mark at(List<String> key) =>
      key.fold(this, (mark, part) => mark.inner[part] ??= _Mark());

  _Mark? find(List<String> key) {
    _Mark? mark = this;
    for (final part in key) {
      mark = mark?.inner[part];
    }
    return mark;
  }

  /// A frozen table freezes all that is in it.
  bool isFrozen(List<String> key) {
    _Mark? mark = this;
    for (final part in key) {
      mark = mark?.inner[part];
      if (mark?.frozen ?? false) return true;
    }
    return false;
  }

  bool isDeclared(List<String> key) => find(key)?.declared ?? false;
}

class _Toml {
  _Toml(this.text);

  final String text;
  int at = 0;

  Never _fail(String why) => throw FormatException(why, text, at);

  Match? _take(RegExp pattern) {
    final match = pattern.matchAsPrefix(text, at);
    if (match != null) at = match.end;
    return match;
  }

  bool _eat(String part) {
    if (!text.startsWith(part, at)) return false;
    at += part.length;
    return true;
  }

  Map<String, Object?> document() {
    final root = <String, Object?>{};
    final marks = _Mark();
    final pending = <List<String>>[];
    var header = <String>[];
    while (true) {
      _take(_space);
      if (at == text.length) return root;
      if (_eat('\n')) continue;
      if (text.startsWith('[', at)) {
        for (final key in pending) {
          marks.at(key).declared = true;
        }
        pending.clear();
        header = _header(root, marks);
        _take(_space);
      } else if (!text.startsWith('#', at)) {
        _pair(root, marks, header, pending);
        _take(_space);
      }
      _take(_comment);
      if (at < text.length && !_eat('\n')) _fail('Expected newline');
    }
  }

  List<String> _header(_Table root, _Mark marks) {
    final list = _eat('[[');
    if (!list) at++;
    _take(_space);
    final key = _key();
    if (marks.isFrozen(key) || (!list && marks.isDeclared(key))) {
      _fail('Cannot declare $key twice');
    }
    if (list) marks.at(key).inner.clear();
    marks.at(key).declared = true;
    if (list) {
      final parent = _nest(root, key.sublist(0, key.length - 1));
      final known = parent[key.last] ??= <Object?>[];
      if (known is! List) _fail('Cannot overwrite a value');
      known.add(<String, Object?>{});
    } else {
      _nest(root, key);
    }
    if (!_eat(list ? ']]' : ']')) _fail('Expected the end of a header');
    return key;
  }

  void _pair(
    _Table root,
    _Mark marks,
    List<String> header,
    List<List<String>> pending,
  ) {
    final (key, value) = _keyValue();
    for (var i = 1; i < key.length; i++) {
      final part = [...header, ...key.take(i)];
      if (marks.isDeclared(part)) _fail('Cannot redefine $part');
      pending.add(part);
    }
    final parent = [...header, ...key.take(key.length - 1)];
    if (marks.isFrozen(parent)) _fail('Cannot change $parent');
    final nest = _nest(root, parent);
    if (nest.containsKey(key.last)) _fail('Cannot overwrite a value');
    if (value is Map || value is List) {
      marks.at([...header, ...key]).frozen = true;
    }
    nest[key.last] = value;
  }

  _Table _nest(_Table root, List<String> key, {bool lists = true}) {
    var table = root;
    for (final part in key) {
      Object? next = table[part] ??= <String, Object?>{};
      if (lists && next is List && next.isNotEmpty) next = next.last;
      if (next is! _Table) _fail('Cannot overwrite a value');
      table = next;
    }
    return table;
  }

  (List<String>, Object?) _keyValue() {
    final key = _key();
    if (!_eat('=')) _fail("Expected '=' after a key");
    _take(_space);
    return (key, _value());
  }

  List<String> _key() {
    final key = <String>[];
    do {
      _take(_space);
      final bare = _take(_bare);
      if (bare != null) {
        key.add(bare[0]!);
      } else if (text.startsWith('"', at)) {
        key.add(_basic());
      } else {
        key.add(_take(_literal)?[1] ?? _fail('Invalid key'));
      }
      _take(_space);
    } while (_eat('.'));
    return key;
  }

  Object? _value() {
    if (text.startsWith('"', at)) return _basic(long: _eat('"""'));
    if (text.startsWith("'''", at)) {
      final match = _take(_longLiteral) ?? _fail('Unterminated string');
      return match[1]! + match[2]!;
    }
    if (text.startsWith("'", at)) {
      return _take(_literal)?[1] ?? _fail('Unterminated string');
    }
    if (_eat('true')) return true;
    if (_eat('false')) return false;
    if (_eat('[')) return _array();
    if (_eat('{')) return _inline();
    return _moment() ?? _numeral() ?? _fail('Invalid value');
  }

  String _basic({bool long = false}) {
    if (long) {
      _eat('\n');
    } else {
      at++;
    }
    final out = StringBuffer();
    while (true) {
      final plain = _take(_plain);
      if (plain != null) {
        out.write(plain[0]);
      } else if (_eat(long ? '"""' : '"')) {
        // Two more quotes at the end belong to the text.
        for (var i = 0; long && i < 2 && _eat('"'); i++) {
          out.write('"');
        }
        return '$out';
      } else if (long && _eat('"')) {
        out.write('"');
      } else if (long && _eat('\n')) {
        out.write('\n');
      } else if (!long || _take(_fold) == null) {
        final match = _take(_escape) ?? _fail('Bad character in a string');
        out.write(
          _escapes[match[1]] ?? _rune(match[2] ?? match[3] ?? match[4]!),
        );
      }
    }
  }

  String _rune(String hex) {
    final rune = int.parse(hex, radix: 16);
    if (rune > 0x10ffff || (rune >= 0xd800 && rune < 0xe000)) {
      _fail('No Unicode scalar value');
    }
    return String.fromCharCode(rune);
  }

  List<Object?> _array() {
    final out = <Object?>[];
    while (true) {
      _take(_gap);
      if (_eat(']')) return out;
      out.add(_value());
      _take(_gap);
      if (_eat(']')) return out;
      if (!_eat(',')) _fail('Unclosed array');
    }
  }

  _Table _inline() {
    final out = <String, Object?>{};
    final marks = _Mark();
    while (true) {
      _take(_gap);
      if (_eat('}')) return out;
      final (key, value) = _keyValue();
      if (marks.isFrozen(key)) _fail('Cannot change $key');
      final nest = _nest(out, key.sublist(0, key.length - 1), lists: false);
      if (nest.containsKey(key.last)) _fail('Duplicate key ${key.last}');
      nest[key.last] = value;
      if (value is Map || value is List) marks.at(key).frozen = true;
      _take(_gap);
      if (_eat('}')) return out;
      if (!_eat(',')) _fail('Unclosed inline table');
    }
  }

  PythonMoment? _moment() {
    int of(String? digits) => int.parse(digits ?? '0');
    final date = _take(_date);
    if (date == null) {
      final time = _take(_time);
      if (time == null) return null;
      return PythonMoment(
        time: (of(time[1]), of(time[2]), of(time[3])),
        fraction: time[4] ?? '',
      );
    }
    final offset = of(date[10]) * 60 + of(date[11]);
    return PythonMoment(
      date: (of(date[1]), of(date[2]), of(date[3])),
      time: date[4] == null ? null : (of(date[4]), of(date[5]), of(date[6])),
      fraction: date[7] ?? '',
      offset: date[9] == null
          ? (date[8] == null ? null : 0)
          : (date[9] == '-' ? -offset : offset),
    );
  }

  Object? _numeral() {
    BigInt read(String digits, int radix) =>
        BigInt.parse(digits.replaceAll('_', ''), radix: radix);
    final based = _take(_based);
    if (based != null) {
      return _whole(switch (based) {
        Match() when based[1] != null => read(based[1]!, 16),
        Match() when based[2] != null => read(based[2]!, 2),
        _ => read(based[3]!, 8),
      });
    }
    final number = _take(_number);
    if (number != null) {
      return number[1]!.isEmpty
          ? _whole(read(number[0]!, 10))
          : pythonFloatOf(number[0]);
    }
    final odd = _take(_odd);
    if (odd == null) return null;
    final size = odd[2] == 'inf' ? double.infinity : double.nan;
    return odd[1] == '-' ? -size : size;
  }

  Object _whole(BigInt number) => number.isValidInt ? number.toInt() : number;
}
