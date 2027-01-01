import 'dart:io';

import 'package:focus_project/src/errors.dart';
import 'package:focus_project/src/files.dart';
import 'package:focus_project/src/interval.dart';
import 'package:focus_project/src/json.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:focus_project/src/sources/leetcode.dart';
import 'package:python_compat/lock.dart';
import 'package:python_compat/python_compat.dart';

/// The longest gap between two beats of the timer that still counts.
const double maxGapSeconds = 600;

/// From this day on, the timer pays only for time that real work backs.
const Day backingFrom = Day(2026, 11, 8);

/// How far apart two pieces of work may be and still back what is between.
const double bridgeSeconds = 1200;

/// How far ahead of the clock an event may be.
const double maxSkewSeconds = 120;

const List<String> _sources = [
  'browser',
  'leetcode',
  'sql_drills',
  'timer',
  'tutor',
];
const List<String> _kinds = ['checkin', 'heartbeat', 'start', 'stop'];
const List<String> _devices = ['pc', 'phone'];
const Set<String> _backing = {'tutor', 'sql_drills', 'leetcode'};

class _Event {
  _Event(Map<String, Object?> row, this.ts)
    : source = row['source'],
      kind = row['kind'];

  final double ts;
  final Object? source;
  final Object? kind;

  /// A card that was answered in the tutor: it keeps the timer alive.
  bool get isBeat => source == 'tutor' && kind == 'heartbeat';

  bool get isTimer => source == 'timer';
}

/// The log of work: the timer, and every program that sends heartbeats.
extension ActivityLog on FocusProjects {
  File get _log => file('activity.jsonl');

  /// Adds one event to the log.
  ///
  /// [project] is the project active at [at] if it is null. Throws a
  /// [FocusProjectException] for an unknown [source], [kind] or [device], and
  /// for a time more than [maxSkewSeconds] ahead of the clock.
  Future<void> recordActivity(
    String source,
    String kind, {
    DateTime? at,
    String? project,
    String device = 'pc',
    Map<String, Object?> meta = const {},
  }) async {
    void check(String value, List<String> known, String label) {
      if (known.contains(value)) return;
      throw FocusProjectException(
        'unknown $label ${pythonReprOf(value)}; '
        'expected one of ${reprOfAll(known)}',
      );
    }

    check(source, _sources, 'source');
    check(kind, _kinds, 'kind');
    check(device, _devices, 'dev');
    final now = clock();
    final when = at ?? now;
    final ahead = secondsOf(when) - secondsOf(now);
    if (secondsOf(when) > secondsOf(now) + maxSkewSeconds) {
      throw FocusProjectException(
        'ts is ${ahead.toStringAsFixed(0)} s ahead of the clock '
        '(max ${maxSkewSeconds.toStringAsFixed(0)} s)',
      );
    }
    final line = pythonJsonEncode({
      'ts': secondsOf(when),
      'source': source,
      'kind': kind,
      'project': project ?? active(Day.of(when))?.id,
      'dev': device,
      'meta': meta,
    }, compact: true);
    await withLock(_log.path, () async => appendLine(_log, line));
  }

  /// The events of the project [id] in the order of time.
  List<_Event> _eventsOf(String id) {
    if (!_log.existsSync()) return const [];
    final events = <(int, _Event)>[];
    for (final line in pythonSplitLines(_log.readAsStringSync())) {
      final Object? row;
      try {
        row = pythonJsonDecode(line);
      } on FormatException {
        continue;
      }
      if (row is! Map<String, Object?> || row['project'] != id) continue;
      final ts = switch (row['ts']) {
        final num ts => ts.toDouble(),
        final BigInt ts => ts.toDouble(),
        _ => null,
      };
      if (ts != null) events.add((events.length, _Event(row, ts)));
    }
    // Events of one moment keep the order of the file; `sort` alone may not.
    events.sort((a, b) {
      final byTime = a.$2.ts.compareTo(b.$2.ts);
      return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
    });
    return [for (final (_, event) in events) event];
  }

  /// The unbroken sessions of the project [id]; each ends at its last beat.
  List<Interval> sessionsOf(String id) => merged(_timerSpans(_eventsOf(id)));

  /// The spans of the timer of [project] that count on [day], and those that
  /// no real work backs.
  ({List<Interval> backed, List<Interval> unbacked}) splitTimer(
    Day day,
    Project project,
  ) => _split(day, project, _eventsOf(project.id));

  ({List<Interval> backed, List<Interval> unbacked}) _split(
    Day day,
    Project project,
    List<_Event> events,
  ) {
    final spans = _timerSpans(events);
    if (day < backingFrom) return (backed: spans, unbacked: const []);
    final times = [
      for (final event in events)
        if (_backing.contains(event.source)) event.ts,
    ];
    try {
      times.addAll(submissionTimes(project));
    } on Object catch (error) {
      log('leetcode backing unavailable, heartbeats only: $error');
    }
    times.sort();
    return (
      backed: [...spans.where((span) => _isBacked(span, times))],
      unbacked: [...spans.where((span) => !_isBacked(span, times))],
    );
  }

  /// The time of the timer that counts on [day], and every heartbeat.
  List<Interval> activityIntervals(Day day, Project project) {
    final events = _eventsOf(project.id);
    return [
      ..._split(day, project, events).backed,
      for (final event in events)
        if (!event.isTimer) heartbeatInterval(event.ts),
    ];
  }
}

/// The spans between two beats of the timer that are close enough.
///
/// A beat of the tutor carries an open segment on, and never opens one.
List<Interval> _timerSpans(List<_Event> events) {
  final spans = <Interval>[];
  double? last;
  for (final event in events) {
    if (!event.isBeat &&
        !(event.isTimer &&
            const {'start', 'checkin', 'stop'}.contains(event.kind))) {
      continue;
    }
    final onTime = last != null && event.ts - last <= maxGapSeconds;
    if (onTime) spans.add((last, event.ts));
    last = (event.isBeat ? onTime : event.kind != 'stop') ? event.ts : null;
  }
  return spans;
}

/// Whether real work lies in [span], just before it, or on both sides of it.
bool _isBacked(Interval span, List<double> times) {
  final (start, end) = span;
  if (times.any((time) => start - heartbeatSeconds <= time && time <= end)) {
    return true;
  }
  for (var i = 1; i < times.length; i++) {
    final (before, after) = (times[i - 1], times[i]);
    if (before <= start && end <= after && after - before <= bridgeSeconds) {
      return true;
    }
  }
  return false;
}
