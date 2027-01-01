import 'dart:math';

import 'package:python_compat/python_compat.dart';

/// From one moment to another, in unix seconds.
typedef Interval = (double start, double end);

/// Each heartbeat vouches for the five minutes before it.
const double heartbeatSeconds = 300;

/// What a heartbeat at [ts] covers.
Interval heartbeatInterval(double ts) => (ts - heartbeatSeconds, ts);

/// From local midnight to the next one.
Interval dayBounds(Day day) =>
    (secondsOf(day.start), secondsOf((day + 1).start));

/// What of [spans] lies in [bounds].
List<Interval> clip(List<Interval> spans, Interval bounds) => [
  for (final (start, end) in spans)
    if (min(end, bounds.$2) > max(start, bounds.$1))
      (max(start, bounds.$1), min(end, bounds.$2)),
];

List<Interval> _sorted(List<Interval> spans) => [...spans]
  ..sort((a, b) {
    final byStart = a.$1.compareTo(b.$1);
    return byStart != 0 ? byStart : a.$2.compareTo(b.$2);
  });

/// [spans] in order, with no overlap.
List<Interval> merged(List<Interval> spans) {
  final out = <Interval>[];
  for (final (start, end) in _sorted(spans)) {
    if (out.isNotEmpty && start <= out.last.$2) {
      out.last = (out.last.$1, max(out.last.$2, end));
    } else {
      out.add((start, end));
    }
  }
  return out;
}

/// How many seconds [spans] cover; a second that is there twice counts once.
double unionSeconds(List<Interval> spans) {
  var total = 0.0;
  var covered = double.negativeInfinity;
  for (final (start, end) in _sorted(spans)) {
    if (end <= covered) continue;
    total += end - max(start, covered);
    covered = end;
  }
  return total;
}

/// The whole minutes in [seconds], as Python's `int(seconds // 60)`.
int wholeMinutes(double seconds) => ((seconds - seconds % 60) / 60).round();
