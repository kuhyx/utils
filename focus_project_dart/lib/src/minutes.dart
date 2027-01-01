import 'dart:async';
import 'dart:math' show max, min;

import 'package:focus_project/src/interval.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:focus_project/src/sources/activity.dart';
import 'package:focus_project/src/sources/browser.dart';
import 'package:focus_project/src/sources/leetcode.dart';
import 'package:python_compat/python_compat.dart';

/// The most minutes that a day can leave for the next one.
const int bankCap = 60;

/// One day: the minutes worked, those taken from the bank, those left in it.
class Balance {
  /// See the fields.
  const Balance({this.own = 0, this.carriedIn = 0, this.carryOut = 0});

  /// The minutes worked on the day, with no limit.
  final int own;

  /// What the day before left.
  final int carriedIn;

  /// What is left for the next day.
  final int carryOut;

  /// The minutes that the bank pays; they are spent first, so the number does
  /// not change during the day.
  int paidBank(int daily) => min(carriedIn, daily);

  /// The minutes that the work of the day pays.
  int paidOwn(int daily) => min(own, daily - paidBank(daily));

  /// The minutes that count: both together, up to [daily].
  int counted(int daily) => min(daily, own + carriedIn);
}

/// The balances of [project], worked out from its first day on.
///
/// Each day needs the one before, and each asks the tracker: one chain for
/// many days asks once.
class BalanceChain {
  /// No day is worked out yet; nothing after [_now] counts.
  BalanceChain(this._projects, this.project, this._now);

  /// The project of the balances.
  final Project project;

  final FocusProjects _projects;
  final DateTime _now;
  final List<Balance> _days = [];

  /// The balance of [day], which must be a day of the project.
  Future<Balance> on(Day day) async {
    while (_days.length <= day.since(project.start)) {
      final at = project.start + _days.length;
      final bank = _days.isEmpty ? 0 : _days.last.carryOut;
      final spans = await _projects.workedSpans(at, project);
      final own = wholeMinutes(
        unionSeconds(clip(spans, (double.negativeInfinity, secondsOf(_now)))),
      );
      _days.add(
        Balance(
          own: own,
          carriedIn: bank,
          carryOut: min(bankCap, max(0, own + bank - project.dailyOn(at))),
        ),
      );
    }
    return _days[day.since(project.start)];
  }
}

/// The minutes of work on a day.
extension FocusMinutes on FocusProjects {
  /// What each source saw on [day], cut to the day.
  ///
  /// A source that fails adds nothing and stops no other one.
  Future<Map<String, List<Interval>>> spansBySource(
    Day day,
    Project project,
  ) async {
    final bounds = dayBounds(day);
    final sources = <String, FutureOr<List<Interval>> Function()>{
      'activity': () => activityIntervals(day, project),
      'leetcode': () => leetcodeIntervals(project),
      'browser': () => browserIntervals(day, project),
    };
    final found = <String, List<Interval>>{};
    for (final MapEntry(key: name, value: spans) in sources.entries) {
      try {
        found[name] = clip(await spans(), bounds);
      } on Object catch (error) {
        log('source $name: failed, contributes 0: $error');
        found[name] = const [];
      }
    }
    return found;
  }

  /// All that [spansBySource] found, in one list.
  Future<List<Interval>> workedSpans(Day day, Project project) async => [
    for (final spans in (await spansBySource(day, project)).values) ...spans,
  ];

  Project? _activeOrNone(Day day) {
    try {
      return active(day);
    } on Exception catch (error) {
      log('focus projects unreadable, 0 minutes: $error');
      return null;
    }
  }

  /// The balance of [day]; all 0 with no project or a broken registry.
  Future<Balance> balance(Day day, {DateTime? now}) async {
    final project = _activeOrNone(day);
    return project == null
        ? const Balance()
        : await BalanceChain(this, project, now ?? clock()).on(day);
  }

  /// The minutes of work that count on [day]; nothing after [now] does.
  Future<int> minutesFor(Day day, {DateTime? now}) async {
    final project = _activeOrNone(day);
    if (project == null) return 0;
    final chain = BalanceChain(this, project, now ?? clock());
    return (await chain.on(day)).counted(project.dailyOn(day));
  }

  /// The minutes of the timer on [day] that no real work backs.
  ///
  /// They are shown, and never paid.
  Future<int> unbackedMinutesFor(Day day, {DateTime? now}) async {
    final project = _activeOrNone(day);
    if (project == null) return 0;
    final (start, end) = dayBounds(day);
    final bounds = (start, min(end, secondsOf(now ?? clock())));
    final List<Interval> unbacked;
    try {
      unbacked = clip(splitTimer(day, project).unbacked, bounds);
    } on Exception catch (error) {
      log('activity log unreadable, 0 unbacked: $error');
      return 0;
    }
    final counted = clip(await workedSpans(day, project), bounds);
    return wholeMinutes(
      unionSeconds([...unbacked, ...counted]) - unionSeconds(counted),
    );
  }
}
