import 'package:focus_project/src/evidence.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:focus_project/src/sources/activity.dart';
import 'package:focus_project/src/validate.dart';
import 'package:focus_project/src/wall_time.dart';
import 'package:python_compat/python_compat.dart';

/// How long before a trip the phone must be ready.
const Duration phoneLead = Duration(hours: 12);

/// A score counts only after a session of this many seconds.
const int mockSessionSeconds = 90 * 60;

/// Where a milestone stands.
enum MilestoneState {
  /// Not done, and there is time.
  pending,

  /// Done in time.
  done,

  /// Not done in time.
  missed,

  /// Done, but too late.
  lateDone('late_done'),

  /// Past its time, and nobody could check it: it counts as not done.
  unknown;

  const MilestoneState([this._label]);

  final String? _label;

  /// The name in the status.
  String get label => _label ?? name;
}

/// One duty of an interview project.
///
/// It is worked out from the project and the evidence each time, and is stored
/// nowhere, so nobody can move it or tick it off in a file.
class Milestone {
  /// The duty [id], due at [due].
  const Milestone(this.id, this.due, this.state);

  /// For example `mock` or `phone:2026-11-21`.
  final String id;

  /// When it must be done.
  final WallTime due;

  /// Where it stands.
  final MilestoneState state;

  /// Whether it is done, in time or late.
  bool get completed =>
      state == MilestoneState.done || state == MilestoneState.lateDone;

  /// Whether its time has passed and it is not done.
  bool get red =>
      state == MilestoneState.missed || state == MilestoneState.unknown;

  /// The row in the status.
  Map<String, Object?> toJson() => {
    'id': id,
    'due': '$due',
    'state': state.label,
  };
}

/// The duties of an interview project, and the lock that they may cause.
extension MilestoneRules on FocusProjects {
  /// The milestones of [project] at [now], the earliest first.
  ///
  /// None for a focus project. It may throw a `FileSystemException`.
  List<Milestone> milestones(Project project, {DateTime? now}) =>
      milestonesAt(project, now == null ? wallNow : WallTime.of(now));

  /// [milestones] for a time on the clock on the wall.
  List<Milestone> milestonesAt(Project project, WallTime now) {
    final test = project.testAt;
    if (project.kind != interviewKind || test == null) return const [];
    final rows = evidenceOf(project.id);
    return [
      for (final MapEntry(key: id, value: due) in _plan(
        project,
        test.day,
        now,
        rows,
      ).entries)
        _judge(id, due, rows, project, now),
    ]..sort((a, b) {
      final byDue = a.due.compareTo(b.due);
      return byDue != 0 ? byDue : compareByCodePoint(a.id, b.id);
    });
  }

  /// The earliest milestone that is overdue and locks the PC, or null.
  ///
  /// It locks on every day of the project but the day of the test. It knows
  /// nothing of free days and sick days: ask for those first. What cannot be
  /// read causes no lock.
  Milestone? owedLock({DateTime? now}) {
    final at = now == null ? wallNow : WallTime.of(now);
    try {
      final project = active(at.day);
      final test = project?.testAt;
      if (project == null || test == null || at.day >= test.day) return null;
      return milestonesAt(
        project,
        at,
      ).where((item) => !item.completed && at >= item.due).firstOrNull;
    } on Exception catch (error) {
      log('interview state unreadable, no milestone lock: $error');
      return null;
    }
  }

  Milestone _judge(
    String id,
    WallTime due,
    List<Evidence> rows,
    Project project,
    WallTime now,
  ) {
    var unknown = false;
    final WallTime? doneAt;
    switch (id.split(':').first) {
      case 'rules':
        doneAt = rows.firstOf(id, 'file')?.at;
      case 'mock':
        doneAt = _mockDone(id, rows, project);
      case 'slot':
        doneAt = _slotDone(id, rows);
      case 'trip_ask':
        // An answer with no row was given when the project was made.
        doneAt = project.weekendAnswers.containsKey(_dayIn(id))
            ? rows.firstOf(id, 'answer')?.at ?? WallTime.ofMs(0)
            : null;
      default:
        final tap = rows.firstOf(id, 'tap');
        final checks = rows.checksOf(id);
        final passed = checks.passedMs;
        doneAt = tap == null || passed == null
            ? null
            : _later(tap.at, WallTime.ofMs(passed));
        unknown = tap != null && checks.latest == null;
    }
    return Milestone(id, due, switch (doneAt) {
      final done? when done <= due => MilestoneState.done,
      _? => MilestoneState.lateDone,
      null when now < due => MilestoneState.pending,
      null => unknown ? MilestoneState.unknown : MilestoneState.missed,
    });
  }

  /// The first score after the end of a session that was long enough.
  WallTime? _mockDone(String id, List<Evidence> rows, Project project) {
    final ends = [
      for (final (start, end) in sessionsOf(project.id))
        if (end - start >= mockSessionSeconds) end,
    ];
    return rows
        .where(
          (row) =>
              row.milestone == id &&
              row.kind == 'score' &&
              ends.any((end) => end <= row.ms / 1000),
        )
        .firstOrNull
        ?.at;
  }
}

WallTime _later(WallTime a, WallTime b) => b > a ? b : a;

Day _dayIn(String id) => Day.parse(id.substring(id.indexOf(':') + 1));

/// Done once the last slot has a tap that confirms it.
WallTime? _slotDone(String id, List<Evidence> rows) {
  final slot = rows.lastOf(id, 'slot');
  if (slot == null) return null;
  final tap = rows.firstOf(id, 'slot_confirm', sinceMs: slot.ms);
  return tap == null ? null : _later(slot.at, tap.at);
}

/// When the phone must be ready: 12 hours before the trip, or the moment the
/// trip was announced if that is later than 12 hours before this.
WallTime _tripDue(Day start, int enteredMs) {
  final due = WallTime(start) - phoneLead;
  if (enteredMs <= 0) return due;
  final entered = WallTime.ofMs(enteredMs);
  return due.since(entered) < phoneLead ? entered : due;
}

/// Each milestone of the interview [project] with the time it is due.
Map<String, WallTime> _plan(
  Project project,
  Day testDay,
  WallTime now,
  List<Evidence> rows,
) {
  final dues = {
    'rules': WallTime(project.start, 23, 59),
    'mock': WallTime(testDay - 2, 23, 59),
    'slot': WallTime(testDay - 1, 12),
  };
  for (final saturday in saturdaysOf(project)) {
    final askId = 'trip_ask:$saturday';
    final askDue = WallTime(saturday - 2, 23, 59);
    final phoneDue = WallTime(saturday) - phoneLead;
    dues[askId] = askDue;
    if (project.trips.any((trip) => trip.covers(saturday))) continue;
    final answerMs = rows.firstOf(askId, 'answer')?.ms;
    // No answer in time is a trip. A "no" that came when the phone was already
    // due does not wipe out that duty.
    final isTrip = switch (project.weekendAnswers[saturday]) {
      null => now >= askDue,
      true => true,
      false => answerMs != null && answerMs >= phoneDue.ms,
    };
    if (isTrip) dues['phone:$saturday'] = phoneDue;
  }
  for (final trip in project.trips) {
    dues['phone:${trip.start}'] = _tripDue(trip.start, trip.enteredMs);
  }
  return dues;
}
