/// One day of the calendar, without a time or a zone: Python's `date`.
///
/// A [DateTime] will not do: adding 24 hours to a local midnight misses the
/// next one when the clock changes.
class Day implements Comparable<Day> {
  /// The day with these numbers; they are not checked.
  const Day(this.year, this.month, this.day);

  /// The day the clock on the wall shows at [moment].
  factory Day.of(DateTime moment) {
    final local = moment.toLocal();
    return Day(local.year, local.month, local.day);
  }

  factory Day._utc(DateTime utc) {
    if (utc.year < 1 || utc.year > 9999) {
      throw RangeError.range(utc.year, 1, 9999, 'year');
    }
    return Day(utc.year, utc.month, utc.day);
  }

  /// Reads what `date.fromisoformat` reads, throws a [FormatException] else.
  ///
  /// `2026-10-20`, `20261020`, `2026-W43`, `2026W43`, `2026-W43-2`, `2026W432`.
  factory Day.parse(String text) =>
      tryParse(text) ?? (throw FormatException('not an ISO date', text));

  /// [Day.parse], with null for bad text.
  static Day? tryParse(String text) {
    final plain = _plain.firstMatch(text);
    if (plain != null) {
      final found = Day(
        int.parse(plain[1]!),
        int.parse(plain[3]!),
        int.parse(plain[4]!),
      );
      final kept = DateTime.utc(found.year, found.month, found.day);
      return found.year >= 1 &&
              kept.month == found.month &&
              kept.day == found.day
          ? found
          : null;
    }
    final week = _week.firstMatch(text);
    if (week == null) return null;
    final year = int.parse(week[1]!);
    final number = int.parse(week[3]!);
    final weekday = int.parse(week[4] ?? '1');
    if (year < 1 || weekday < 1 || weekday > 7) return null;
    if (number < 1 || number > _weeksIn(year)) return null;
    final at = _firstMonday(
      year,
    ).add(Duration(days: (number - 1) * 7 + weekday - 1));
    return at.year < 1 || at.year > 9999 ? null : Day._utc(at);
  }

  /// The last day Python knows; a switch parked here never comes.
  static const Day max = Day(9999, 12, 31);

  static final RegExp _plain = RegExp(
    r'^([0-9]{4})(-?)([0-9]{2})\2([0-9]{2})$',
  );
  static final RegExp _week = RegExp(
    r'^([0-9]{4})(-?)W([0-9]{2})(?:\2([0-9]))?$',
  );

  /// The year, 1 to 9999.
  final int year;

  /// The month, 1 to 12.
  final int month;

  /// The day of the month, from 1.
  final int day;

  DateTime get _date => DateTime.utc(year, month, day);

  /// 1 (Monday) to 7 (Sunday), as [DateTime.weekday] counts.
  int get weekday => _date.weekday;

  /// Midnight on the local clock.
  DateTime get start => DateTime(year, month, day);

  /// The last microsecond of the day on the local clock.
  DateTime get end => DateTime(year, month, day, 23, 59, 59, 999, 999);

  /// The day [days] later; it throws a [RangeError] past the year 9999.
  Day operator +(int days) => Day._utc(_date.add(Duration(days: days)));

  /// The day [days] earlier.
  Day operator -(int days) => this + -days;

  /// How many days this is after [other].
  int since(Day other) => _date.difference(other._date).inDays;

  int get _key => (year * 100 + month) * 100 + day;

  /// Whether this comes before [other].
  bool operator <(Day other) => _key < other._key;

  /// Whether this is [other] or comes before it.
  bool operator <=(Day other) => _key <= other._key;

  /// Whether this comes after [other].
  bool operator >(Day other) => _key > other._key;

  /// Whether this is [other] or comes after it.
  bool operator >=(Day other) => _key >= other._key;

  @override
  int compareTo(Day other) => _key.compareTo(other._key);

  @override
  bool operator ==(Object other) => other is Day && other._key == _key;

  @override
  int get hashCode => _key.hashCode;

  /// `2026-10-20`, as `date.isoformat` writes it.
  @override
  String toString() =>
      '${'$year'.padLeft(4, '0')}-${'$month'.padLeft(2, '0')}-'
      '${'$day'.padLeft(2, '0')}';
}

/// The Monday of ISO week 1: the week that holds 4 January.
DateTime _firstMonday(int year) {
  final fourth = DateTime.utc(year, 1, 4);
  return fourth.subtract(Duration(days: fourth.weekday - 1));
}

int _weeksIn(int year) =>
    _firstMonday(year + 1).difference(_firstMonday(year)).inDays ~/ 7;

/// Unix seconds of [moment], as Python's `datetime.timestamp` gives them.
double secondsOf(DateTime moment) => moment.microsecondsSinceEpoch / 1000000;

/// The local day of a unix time, as `datetime.fromtimestamp` rounds it.
///
/// Null for NaN and for a time outside the years 1 to 9999, where Python
/// raises an error.
Day? dayOfSeconds(double seconds) {
  // Inside year 1 and year 9999 by more than any zone's offset.
  if (!(seconds > -62135500000 && seconds < 253402200000)) return null;
  final whole = seconds.truncateToDouble();
  final micros = _halfEven((seconds - whole) * 1000000);
  return Day.of(
    DateTime.fromMicrosecondsSinceEpoch(whole.toInt() * 1000000 + micros),
  );
}

int _halfEven(double value) {
  final floor = value.floorToDouble();
  final rest = value - floor;
  final up = rest > 0.5 || (rest == 0.5 && floor.toInt().isOdd);
  return floor.toInt() + (up ? 1 : 0);
}
