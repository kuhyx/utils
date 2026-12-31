import 'dart:io';

import 'package:earned_time/src/cs2_lock.dart';
import 'package:earned_time/src/focus.dart';
import 'package:earned_time/src/ladder.dart';
import 'package:earned_time/src/leisure.dart';
import 'package:earned_time/src/match.dart';
import 'package:earned_time/src/policy.dart';
import 'package:earned_time/src/switch_file.dart';
import 'package:python_compat/python_compat.dart';

/// The focus project that is active on a day; null for none.
typedef FocusLookup = FocusProject? Function(Day day);

/// All that the rules read from outside: files, programs, the clock.
///
/// Its methods are in extensions, one for each job. A test gives its own
/// paths and functions, so it can never read a real ledger or a real switch.
class EarnedTime {
  /// The rules over the real system.
  ///
  /// `focus` is null in an app without a reader of focus projects: that is
  /// logged once.
  EarnedTime({
    required this._focus,
    this.lock = lockDay,
    this.leisurePath = leisureSwitchPath,
    this.sevenPath = sevenSwitchPath,
    this.oldRegistry = earners,
    this.tutorRegistry = tutorEarners,
    this.clock = DateTime.now,
    Log? log,
  }) : log = log ?? stderr.writeln;

  final FocusLookup? _focus;
  final Set<String> _warned = {};

  /// Asks cs2-guard what a day still owes.
  final LockReader lock;

  /// The switch file of the leisure budget.
  final String leisurePath;

  /// The switch file of the 07:00 alarm.
  final String sevenPath;

  /// The registry of the days before [tutorFrom].
  final List<Earner> oldRegistry;

  /// The registry from [tutorFrom] on.
  final List<Earner> tutorRegistry;

  /// Tells the time.
  final DateTime Function() clock;

  /// Where warnings go.
  final Log log;

  /// The day on the clock.
  Day get today => Day.of(clock());

  /// The focus project of [day]; null for none and for any failure.
  FocusProject? activeProject(Day day) {
    final focus = _focus;
    if (focus == null) {
      _warnOnce('no reader of focus projects was given');
      return null;
    }
    try {
      return focus(day);
    } on Object catch (error) {
      _warnOnce('focus_project unusable (${error.runtimeType}: $error)');
      return null;
    }
  }

  void _warnOnce(String message) {
    if (_warned.add(message)) {
      log('$message; behaving as if no project is active');
    }
  }

  /// The first day of the leisure budget; it reads the switch file each time.
  Day leisureFrom() => switchDay(leisurePath, leisureParked);

  /// The first day the alarm rings at 07:00 or earlier; [Day.max] for never.
  Day sevenFrom() => switchDay(sevenPath, Day.max);

  /// Whether the gaming day [day] is on the leisure budget.
  bool leisureActive(Day day) => gamingEnforced(day) && day >= leisureFrom();

  /// The gaming base of [day] before any cut.
  int gamingBaseMinutesFor(Day day) => baseMinutes(leisure: leisureActive(day));

  /// The gaming cap of [day].
  int gamingCeilingMinutesFor(Day day) =>
      ceilingMinutes(leisure: leisureActive(day));

  /// How many minutes the ceiling of [day] is before 23:00.
  ///
  /// The switch file is not read for a day before [earlyFrom], so no date in
  /// it can change an old day.
  int earlierBy(Day day) {
    if (day < earlyFrom) return 0;
    return day >= sevenFrom() ? sevenMinutes : earlyMinutes;
  }

  /// The latest shutdown [day] can earn, in minutes after midnight.
  int shutdownCeilingFor(Day day) => onLadder(day)
      ? 24 * 60 + wakeMinutes - 8 * 60 - earlierBy(day)
      : shutdownCeilingMinutes;
}
