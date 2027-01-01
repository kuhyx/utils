import 'package:python_compat/python_compat.dart';

/// A time as the clock on the wall shows it, without a zone.
///
/// Python's naive `datetime`: it compares and subtracts the digits, so 12
/// hours before midnight is noon also on the day the clock changes.
class WallTime implements Comparable<WallTime> {
  /// [hour]:[minute] on [day].
  WallTime(Day day, [int hour = 0, int minute = 0])
    : this._(DateTime.utc(day.year, day.month, day.day, hour, minute));

  const WallTime._(this._digits, [this._moment]);

  /// What the local clock shows at [moment].
  factory WallTime.of(DateTime moment) {
    final at = moment.toLocal();
    return WallTime._(
      DateTime.utc(
        at.year,
        at.month,
        at.day,
        at.hour,
        at.minute,
        at.second,
        0,
        at.millisecond * 1000 + at.microsecond,
      ),
      at,
    );
  }

  /// The local time of unix milliseconds.
  factory WallTime.ofMs(int ms) =>
      WallTime.of(DateTime.fromMillisecondsSinceEpoch(ms));

  /// Reads what `datetime.fromisoformat` reads; null for other text and for a
  /// time with a zone.
  static WallTime? tryParse(String text) {
    final day = Day.tryParse(text);
    if (day != null) return WallTime(day);
    if (text.endsWith(':')) return null;
    final utc = pythonInstantOf('${text}Z');
    return utc == null ? null : WallTime._(utc.toUtc());
  }

  // The digits, kept in UTC, where no hour is missing or there twice.
  final DateTime _digits;

  // The moment it was read from: the digits of one hour a year fit two.
  final DateTime? _moment;

  /// The day on the calendar.
  Day get day => Day(_digits.year, _digits.month, _digits.day);

  /// The moment at which the local clock shows this.
  DateTime toDateTime() =>
      _moment ??
      DateTime(
        _digits.year,
        _digits.month,
        _digits.day,
        _digits.hour,
        _digits.minute,
        _digits.second,
        _digits.millisecond,
        _digits.microsecond,
      );

  /// Unix milliseconds, cut as Python's `int(moment.timestamp() * 1000)`.
  int get ms {
    final micros = toDateTime().microsecondsSinceEpoch;
    final part = micros % 1000000;
    return (((micros - part) ~/ 1000000 + part / 1000000) * 1000).truncate();
  }

  /// This much earlier on the clock.
  WallTime operator -(Duration time) => WallTime._(_digits.subtract(time));

  /// The time on the clock from [other] to this.
  Duration since(WallTime other) => _digits.difference(other._digits);

  /// Whether this comes before [other].
  bool operator <(WallTime other) => compareTo(other) < 0;

  /// Whether this is [other] or comes before it.
  bool operator <=(WallTime other) => compareTo(other) <= 0;

  /// Whether this comes after [other].
  bool operator >(WallTime other) => compareTo(other) > 0;

  /// Whether this is [other] or comes after it.
  bool operator >=(WallTime other) => compareTo(other) >= 0;

  @override
  int compareTo(WallTime other) => _digits.compareTo(other._digits);

  @override
  bool operator ==(Object other) =>
      other is WallTime && other._digits == _digits;

  @override
  int get hashCode => _digits.hashCode;

  /// `2026-11-20T18:00:00`, as `datetime.isoformat` writes it.
  @override
  String toString() {
    String two(int part) => '$part'.padLeft(2, '0');
    final micros = _digits.millisecond * 1000 + _digits.microsecond;
    return '${day}T${two(_digits.hour)}:${two(_digits.minute)}'
        ':${two(_digits.second)}'
        '${micros == 0 ? '' : '.${'$micros'.padLeft(6, '0')}'}';
  }
}
