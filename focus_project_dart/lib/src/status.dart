import 'dart:io';

import 'package:focus_project/src/milestones.dart';
import 'package:focus_project/src/minutes.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:python_compat/python_compat.dart';

/// How a day of the active project goes: all that a bar or a screen shows.
class FocusStatus {
  /// The progress of [project] on [day].
  const FocusStatus(
    this.day, {
    this.project,
    this.balance = const Balance(),
    this.unbackedMinutes = 0,
    this.milestones = const [],
  });

  /// The day it is about.
  final Day day;

  /// The active project, or null.
  final Project? project;

  /// The minutes of the day and of the bank.
  final Balance balance;

  /// The minutes of the timer that no real work backs: shown, never paid.
  final int unbackedMinutes;

  /// The duties of an interview project.
  final List<Milestone> milestones;

  /// The minutes behind the day, which may be more than the target.
  int get minutes => balance.own + balance.carriedIn;

  /// The minutes that pay.
  int get countedMinutes => balance.counted(project?.dailyOn(day) ?? 0);

  /// Whether the time of a duty has passed and it is not done.
  bool get missed => milestones.any((item) => item.red);

  /// The same keys as `focus_project.status()` in Python.
  Map<String, Object?> toJson() => {
    'project': project?.id,
    'name': project?.name,
    'minutes': minutes,
    'own_minutes': balance.own,
    'counted_minutes': countedMinutes,
    'carried_in': balance.carriedIn,
    'carry_out': balance.carryOut,
    'daily_minutes': project?.dailyOn(day),
    'unlock_minutes': project?.unlockOn(day),
    'ends': project?.lastDay.toString(),
    'replaces': project?.replacesOn(day) ?? const <String>[],
    'unbacked_minutes': unbackedMinutes,
    'milestones': [for (final item in milestones) item.toJson()],
    'missed': missed,
  };
}

/// The question that i3bar, daily-limits and the screens ask.
extension StatusOfFocus on FocusProjects {
  /// The progress on [day].
  ///
  /// Throws a `RegistryException` for a broken registry. Evidence that cannot
  /// be read shows no milestones.
  Future<FocusStatus> status(Day day) async {
    final project = active(day);
    if (project == null) return FocusStatus(day);
    return FocusStatus(
      day,
      project: project,
      balance: await BalanceChain(this, project, clock()).on(day),
      unbackedMinutes: await unbackedMinutesFor(day),
      milestones: _milestonesToShow(project),
    );
  }

  List<Milestone> _milestonesToShow(Project project) {
    try {
      return milestonesAt(project, wallNow);
    } on FileSystemException catch (error) {
      log('interview evidence unreadable, no milestones shown: $error');
      return const [];
    }
  }
}
