import 'package:python_compat/python_compat.dart';

/// A date, a time or both, with the text that Python's `str` gives.
class PythonMoment {
  /// Throws a [FormatException] for a day that no calendar has.
  factory PythonMoment({
    (int, int, int)? date,
    (int, int, int)? time,
    String fraction = '',
    int? offset,
  }) {
    final out = StringBuffer();
    Day? day;
    if (date != null) {
      final (year, month, dayOfMonth) = date;
      day = Day.parse('${_pad(year, 4)}-${_pad(month)}-${_pad(dayOfMonth)}');
      out.write('$day');
      if (time != null) out.write(' ');
    }
    if (time != null) {
      final (hour, minute, second) = time;
      if (hour > 23 || minute > 59 || second > 59) {
        throw const FormatException('no such time');
      }
      out.write('${_pad(hour)}:${_pad(minute)}:${_pad(second)}');
      final micros = fraction.padRight(6, '0').substring(0, 6);
      if (micros != '000000') out.write('.$micros');
    }
    if (offset != null) {
      if (offset.abs() >= 24 * 60) throw const FormatException('bad offset');
      out
        ..write(offset < 0 ? '-' : '+')
        ..write('${_pad(offset.abs() ~/ 60)}:${_pad(offset.abs() % 60)}');
    }
    return PythonMoment._('$out', time == null ? day : null);
  }

  const PythonMoment._(this.text, this.day);

  /// Python's `str` of it.
  final String text;

  /// The day, when it is a date without a time.
  final Day? day;

  static String _pad(int number, [int width = 2]) =>
      '$number'.padLeft(width, '0');

  @override
  bool operator ==(Object other) => other is PythonMoment && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => text;
}
