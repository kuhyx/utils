import 'package:python_compat/python_compat.dart';

final RegExp _whole = RegExp(r'^[-+]?[0-9]+(?:_[0-9]+)*$');

/// Python's `int(value)` of a value that came from JSON.
///
/// Throws a [FormatException] where Python raises, and for a number past 64
/// bits: no count here is that big.
int intOf(Object? value) => switch (value) {
  final int number => number,
  final bool flag => flag ? 1 : 0,
  final double number when number.isFinite => number.truncate(),
  final String text when _whole.hasMatch(pythonStrip(text)) =>
    int.tryParse(pythonStrip(text).replaceAll('_', '')) ??
        (throw FormatException('too big a number', text)),
  _ => throw FormatException('not a whole number: $value'),
};

/// Whether Python's `if value` takes this value of JSON for true.
bool isTruthy(Object? value) => switch (value) {
  null || false || 0 || '' => false,
  final List<Object?> list => list.isNotEmpty,
  final Map<Object?, Object?> map => map.isNotEmpty,
  _ => true,
};

/// A row of JSON, read with a [FormatException] for what is not right.
extension JsonRow on Map<String, Object?> {
  /// The value of a [key] that must be there.
  Object? need(String key) =>
      containsKey(key) ? this[key] : throw FormatException("no '$key'");

  /// A day in ISO form.
  Day day(String key) => dayOf(need(key));

  /// The texts of a list; none if [key] is not there.
  List<String> texts(String key) => [
    for (final item in rows(key))
      if (item is String) item else throw FormatException('$key holds no text'),
  ];

  /// The items of a list; none if [key] is not there.
  List<Object?> rows(String key) => switch (this[key]) {
    final List<Object?> list => list,
    null when !containsKey(key) => const [],
    _ => throw FormatException('$key is not a list'),
  };
}

/// [value] as a day; it throws a [FormatException] if it is none.
Day dayOf(Object? value) => value is String
    ? Day.parse(value)
    : throw FormatException('not a day: $value');

/// [value] as an object of JSON; a [FormatException] if it is none.
Map<String, Object?> rowOf(Object? value) => value is Map<String, Object?>
    ? value
    : throw const FormatException('not an object');

/// A list of texts as Python prints it: `['a', 'b']`.
String reprOfAll(Iterable<String> texts) =>
    '[${texts.map(pythonReprOf).join(', ')}]';
