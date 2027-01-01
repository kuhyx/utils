import 'package:focus_project/src/errors.dart';
import 'package:focus_project/src/json.dart';
import 'package:python_compat/python_compat.dart';

/// Days away from the PC.
class Trip {
  /// From [start] to [end], both days included.
  const Trip(this.start, this.end, {this.enteredMs = 0});

  /// Reads a row of `projects.json`.
  factory Trip.fromJson(Map<String, Object?> row) => Trip(
    row.day('start'),
    row.day('end'),
    enteredMs: row.containsKey('entered_ms') ? intOf(row['entered_ms']) : 0,
  );

  /// The first day.
  final Day start;

  /// The last day.
  final Day end;

  /// When it was announced, in unix milliseconds; 0 if nobody knows.
  final int enteredMs;

  /// Whether [day] is a day of the trip.
  bool covers(Day day) => start <= day && day <= end;

  /// The row in `projects.json`.
  Map<String, Object?> toJson() => {
    'start': '$start',
    'end': '$end',
    'entered_ms': enteredMs,
  };
}

/// [trips] and [added]: a trip only ever grows.
///
/// A new range that touches an old trip must cover it, and takes its place. It
/// keeps the time of the old one if the start stays.
List<Trip> withTrip(List<Trip> trips, Trip added) {
  var fresh = added;
  final kept = <Trip>[];
  for (final old in trips) {
    if (old.start > fresh.end || fresh.start > old.end) {
      kept.add(old);
    } else if (fresh.start <= old.start && fresh.end >= old.end) {
      if (fresh.start == old.start) {
        fresh = Trip(fresh.start, fresh.end, enteredMs: old.enteredMs);
      }
    } else {
      throw FocusProjectException(
        'a trip may only get stricter: pass a range that covers '
        '${old.start}..${old.end}',
      );
    }
  }
  return [...kept, fresh]..sort((a, b) => a.start.compareTo(b.start));
}
