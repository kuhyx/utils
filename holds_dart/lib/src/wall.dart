/// Wall-clock times without a zone, as Python's naive `datetime` has them.
///
/// A wall time is carried as a UTC [DateTime] whose fields are the local ones.
/// Local [DateTime]s will not do: they cannot hold a time that the spring clock
/// change skips, and their differences are real hours, not hours on the clock.
library;

/// The local wall-clock time of [moment].
DateTime toWall(DateTime moment) {
  final local = moment.toLocal();
  return DateTime.utc(
    local.year,
    local.month,
    local.day,
    local.hour,
    local.minute,
    local.second,
    local.millisecond,
    local.microsecond,
  );
}

/// The local [DateTime] that shows [wall] on the clock.
DateTime fromWall(DateTime wall) => DateTime(
  wall.year,
  wall.month,
  wall.day,
  wall.hour,
  wall.minute,
  wall.second,
  wall.millisecond,
  wall.microsecond,
);

String _pad(int value, [int width = 2]) => value.toString().padLeft(width, '0');

/// `2026-11-04T17:00`, as `isoformat(timespec="minutes")` writes it.
String isoMinutes(DateTime wall) =>
    '${_pad(wall.year, 4)}-${_pad(wall.month)}-${_pad(wall.day)}'
    'T${_pad(wall.hour)}:${_pad(wall.minute)}';

/// `2026-11-04T17:00:00`, as `isoformat(timespec="seconds")` writes it.
String isoSeconds(DateTime wall) => '${isoMinutes(wall)}:${_pad(wall.second)}';

/// `20261104T1700`, the first half of a hold's id.
String compact(DateTime wall) =>
    '${_pad(wall.year, 4)}${_pad(wall.month)}${_pad(wall.day)}'
    'T${_pad(wall.hour)}${_pad(wall.minute)}';

final RegExp _iso = RegExp(
  r'^(\d{4})(-?)(\d{2})\2(\d{2})'
  r'(?:[T ](\d{2})(?::?(\d{2})(?::?(\d{2})(?:[.,](\d{1,9}))?)?)?'
  r'(Z|[+-]\d{2}(?::?\d{2})?)?)?$',
);

/// Reads an ISO time; one with an offset becomes local wall-clock time.
///
/// Stricter than [DateTime.parse], which turns month 13 into January.
/// Throws a [FormatException] on anything else.
DateTime parseWall(String text) {
  final match = _iso.firstMatch(text);
  if (match == null) throw FormatException('not an ISO time', text);
  int part(int group) => int.parse(match.group(group) ?? '0');
  final (year, month, day) = (part(1), part(3), part(4));
  final (hour, minute, second) = (part(5), part(6), part(7));
  final micros = int.parse(
    (match.group(8) ?? '').padRight(6, '0').substring(0, 6),
  );
  final wall = DateTime.utc(year, month, day, hour, minute, second, 0, micros);
  final kept =
      year >= 1 &&
      wall.month == month &&
      wall.day == day &&
      wall.hour == hour &&
      wall.minute == minute &&
      wall.second == second;
  if (!kept) throw FormatException('no such time', text);
  final zone = match.group(9);
  return zone == null ? wall : toWall(wall.subtract(_offset(zone, text)));
}

Duration _offset(String zone, String text) {
  if (zone == 'Z') return Duration.zero;
  final digits = zone.substring(1).replaceAll(':', '');
  final hours = int.parse(digits.substring(0, 2));
  final minutes = digits.length > 2 ? int.parse(digits.substring(2)) : 0;
  if (hours > 23 || minutes > 59) throw FormatException('no such zone', text);
  final size = Duration(hours: hours, minutes: minutes);
  return zone.startsWith('-') ? -size : size;
}

/// The Monday of the ISO week of [wall]: equal for two times of one week.
DateTime isoWeek(DateTime wall) =>
    DateTime.utc(wall.year, wall.month, wall.day - (wall.weekday - 1));
