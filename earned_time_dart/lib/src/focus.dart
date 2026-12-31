import 'dart:math';

import 'package:earned_time/src/ladder.dart';
import 'package:earned_time/src/match.dart';
import 'package:earned_time/src/policy.dart';
import 'package:python_compat/python_compat.dart';

/// The ledger of focus_project, relative to the home directory.
const String focusLedger = '.local/share/focus_project/ledger.json';

/// What this library needs to know of an active focus project.
class FocusProject {
  /// A project that stands in for the gates in [replaces].
  const FocusProject({
    required this.start,
    required this.dailyMinutes,
    required this.replaces,
  });

  /// Its first day.
  final Day start;

  /// The minutes it asks for on the day it was looked up for.
  final int dailyMinutes;

  /// The names of the gates that stand down.
  final Set<String> replaces;
}

/// `full * done / target` rounded down, with [done] from 0 to [target].
int shareMinutes(int full, int done, int target) =>
    target < 1 ? 0 : full * min(max(done, 0), target) ~/ target;

/// Pays a share of [gamingMinutes] and [shutdownMinutes] for a part of a day.
class FocusEarner extends Earner {
  /// See the fields.
  const FocusEarner({
    required super.name,
    required super.label,
    required super.gamingMinutes,
    required super.shutdownMinutes,
    super.kind = EarnerKind.counted,
    super.maxUnits,
    super.penaltyFrom,
    super.confirmedOn,
    super.ledger = focusLedger,
    super.match = focusMatch,
    super.missingLedgerIsNo = true,
    this.cutGamingMinutes = 0,
  });

  /// The gaming cut: all that the replaced gates paid.
  final int cutGamingMinutes;

  @override
  int gamingFor(int units) =>
      shareMinutes(gamingMinutes, capped(units), fullUnits);

  @override
  int shutdownFor(int units, Day day) =>
      shareMinutes(shutdownMinutes, capped(units), fullUnits);

  @override
  List<Object?> get fields => [...super.fields, cutGamingMinutes];
}

/// The earner that pays what [dropped] paid, over [project].
///
/// A full day also pays the gates without a penalty once more, so it matches
/// a full day of the old gates.
FocusEarner focusEarner(FocusProject project, List<Earner> dropped, Day day) {
  int sum(Iterable<int> parts) => parts.fold(0, (total, part) => total + part);
  final cut = sum(dropped.map((item) => item.maxGamingMinutes));
  final free = dropped.where((item) => item.penaltyFrom == null);
  return FocusEarner(
    name: 'focus',
    label: 'Focus',
    gamingMinutes: cut + sum(free.map((item) => item.maxGamingMinutes)),
    cutGamingMinutes: cut,
    shutdownMinutes: sum(
      dropped.map((item) => shutdownUnitsMinutes(item, item.fullUnits, day)),
    ),
    maxUnits: project.dailyMinutes,
    penaltyFrom: project.start,
    confirmedOn: project.start - 1,
  );
}

/// Stands for the focus ledger where readers list every ledger to watch.
const FocusEarner focusWatch = FocusEarner(
  name: 'focus',
  label: 'Focus',
  gamingMinutes: 0,
  shutdownMinutes: 0,
  maxUnits: 1,
);

/// [registry] with the gates of [project] replaced by one focus earner.
List<Earner> withFocus(List<Earner> registry, FocusProject? project, Day day) {
  if (project == null || project.dailyMinutes < 1) return registry;
  final gates = {
    ...project.replaces,
    if (project.replaces.contains('book')) 'reading',
  };
  final dropped = registry.where((e) => gates.contains(e.name)).toList();
  if (dropped.isEmpty) return registry;
  return [
    ...registry.where((e) => !dropped.contains(e)),
    focusEarner(project, dropped, day),
  ];
}
