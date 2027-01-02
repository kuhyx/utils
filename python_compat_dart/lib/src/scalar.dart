import 'package:python_compat/src/day.dart';
import 'package:python_compat/src/text.dart';
import 'package:python_compat/src/write.dart';

/// Python's `text.strip()`.
///
/// It reads code units: a log has thousands of lines, and a regex takes far
/// longer for each of them.
String pythonStrip(String text) {
  var from = 0;
  var to = text.length;
  while (from < to && _isSpace(text.codeUnitAt(from))) {
    from++;
  }
  while (from < to && _isSpace(text.codeUnitAt(to - 1))) {
    to--;
  }
  return text.substring(from, to);
}

// The same characters as `pythonSpaceClass`.
bool _isSpace(int unit) => switch (unit) {
  <= 0x20 => unit >= 0x1c || (unit >= 0x09 && unit <= 0x0d),
  < 0x85 => false,
  0x85 || 0xa0 || 0x1680 || 0x2028 || 0x2029 || 0x202f || 0x205f => true,
  0x3000 => true,
  _ => unit >= 0x2000 && unit <= 0x200a,
};

// All that `str.isprintable` refuses; the plain space is the exception.
final RegExp _unprintable = RegExp(r'[\p{C}\p{Zl}\p{Zp}\p{Zs}]', unicode: true);

/// Python's `repr(text)`, as its error messages quote what a person typed.
String pythonReprOf(String text) {
  final quote = text.contains("'") && !text.contains('"') ? '"' : "'";
  final out = StringBuffer(quote);
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    out.write(switch (char) {
      r'\' => r'\\',
      '\n' => r'\n',
      '\r' => r'\r',
      '\t' => r'\t',
      ' ' => ' ',
      _ when char == quote => '\\$quote',
      _ when !_unprintable.hasMatch(char) => char,
      _ when rune < 0x100 => '\\x${_hex(rune, 2)}',
      _ when rune < 0x10000 => '\\u${_hex(rune, 4)}',
      _ => '\\U${_hex(rune, 8)}',
    });
  }
  return '$out$quote';
}

String _hex(int rune, int width) => rune.toRadixString(16).padLeft(width, '0');

/// Whether Python's `if value` takes a value that came from JSON for true.
bool pythonTruthOf(Object? value) => switch (value) {
  null || false || 0 || '' => false,
  final List<Object?> list => list.isNotEmpty,
  final Map<Object?, Object?> map => map.isNotEmpty,
  _ => true,
};

/// Python's `str(value)` of a value that came from JSON.
String pythonStrOf(Object? value) => switch (value) {
  null => 'None',
  true => 'True',
  false => 'False',
  double.infinity => 'inf',
  double.negativeInfinity => '-inf',
  final double number => number.isNaN ? 'nan' : pythonFloat(number),
  final String text => text,
  final int number => '$number',
  final BigInt number => '$number',
  final List<Object?> list => '[${list.map(_inner).join(', ')}]',
  final Map<Object?, Object?> map =>
    '{${map.entries.map((e) => '${_inner(e.key)}: ${_inner(e.value)}').join(', ')}}',
  _ => pythonJsonEncode(value),
};

/// A value inside a list or an object: a text is quoted.
String _inner(Object? value) =>
    value is String ? pythonReprOf(value) : pythonStrOf(value);

const String _digits = '[0-9]+(?:_[0-9]+)*';
final RegExp _float = RegExp(
  '^[-+]?(?:$_digits(?:\\.(?:$_digits)?)?|\\.$_digits)(?:[eE][-+]?$_digits)?\$',
);
final RegExp _odd = RegExp(
  r'^([-+]?)(?:(inf(?:inity)?)|nan)$',
  caseSensitive: false,
);

/// Python's `float(str(value))` of a value that came from JSON.
///
/// Null where Python raises a `ValueError`. Digits of other scripts, which
/// Python reads too, are null: no gate writes them.
double? pythonFloatOf(Object? value) {
  if (value is double) return value;
  final text = pythonStrip(pythonStrOf(value));
  if (_float.hasMatch(text)) return double.parse(text.replaceAll('_', ''));
  final odd = _odd.firstMatch(text);
  if (odd == null) return null;
  if (odd[2] == null) return double.nan;
  return odd[1] == '-' ? double.negativeInfinity : double.infinity;
}

/// `datetime.fromisoformat(str(value))`; null where Python raises.
///
/// A time without an offset is local time. In years before 1900 Python uses the
/// sun time of the city, Dart the zone of today: no ledger is that old.
DateTime? pythonInstantOf(Object? value) {
  final text = pythonStrOf(value);
  final cut = _dateLength(text);
  if (cut == null || text.length < cut) return null;
  final day = Day.tryParse(text.substring(0, cut));
  if (day == null) return null;
  if (text.length == cut) return day.start;
  // Any one character may stand between the date and the time.
  final wide = (text.codeUnitAt(cut) & 0xfc00) == 0xd800;
  final after = cut + (wide ? 2 : 1);
  return _at(day, text.substring(after));
}

final RegExp _digit = RegExp('[0-9]');
bool _isDigit(String text, int at) => _digit.matchAsPrefix(text, at) != null;

/// How long the date at the start of [text] is, by CPython's own rules.
int? _dateLength(String text) {
  if (text.length < 7) return null;
  if (text.length == 7) return 7;
  if (text[4] == '-') {
    if (text[5] != 'W') return 10;
    if (text.length == 8 || text[8] != '-') return 8;
    if (text.length == 9) return null;
    return text.length > 10 && _isDigit(text, 10) ? 8 : 10;
  }
  if (text[4] != 'W') return 8;
  var end = 7;
  while (end < text.length && _isDigit(text, end)) {
    end++;
  }
  if (end < 9) return end;
  return end.isEven ? 7 : 8;
}

const String _clock =
    '([0-9]{2})(?:(:?)([0-9]{2})(?:%([0-9]{2})(?:[.,]([0-9]+))?)?)?';
final RegExp _time = RegExp(
  '^${_clock.replaceFirst('%', r'\2')}'
  // CPython lets a lone colon stand before the zone: 12:Z, 12:30:Z.
  '(?:(?<![.,][0-9]*):(?=[-+Z]))?'
  '(?:(Z)|([-+])${_clock.replaceFirst('%', r'\9')})?\$',
);

DateTime? _at(Day day, String text) {
  final match = _time.firstMatch(text);
  if (match == null) return null;
  int part(int group) => int.parse(match[group] ?? '0');
  int micros(int group) =>
      int.parse((match[group] ?? '').padRight(6, '0').substring(0, 6));
  final (hour, minute, second) = (part(1), part(3), part(4));
  final late = hour == 24 && minute == 0 && second == 0 && micros(5) == 0;
  if ((hour > 23 && !late) || minute > 59 || second > 59) return null;
  // 24:00 is midnight of the next day.
  if (late && day == Day.max) return null;
  final date = late ? day + 1 : day;
  final (y, m, d, h) = (date.year, date.month, date.day, late ? 0 : hour);
  if (match[6] == null && match[7] == null) {
    return DateTime(y, m, d, h, minute, second, 0, micros(5));
  }
  final utc = DateTime.utc(y, m, d, h, minute, second, 0, micros(5));
  if (match[7] == null) return utc;
  if (part(10) > 59 || part(11) > 59) return null;
  final offset = Duration(
    hours: part(8),
    minutes: part(10),
    seconds: part(11),
    microseconds: micros(12),
  );
  if (offset >= const Duration(days: 1)) return null;
  return match[7] == '-' ? utc.add(offset) : utc.subtract(offset);
}
