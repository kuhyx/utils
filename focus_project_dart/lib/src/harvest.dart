import 'dart:io';

import 'package:focus_project/src/errors.dart';
import 'package:focus_project/src/ledger.dart';
import 'package:focus_project/src/minutes.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:python_compat/python_compat.dart';

/// How many days back a harvest looks: a phone may hand in its work late.
const int harvestDays = 31;

/// Turns the minutes of work into signed rows of the ledger.
extension Harvest on FocusProjects {
  /// Pays what the last [harvestDays] days still miss, or says what failed.
  ///
  /// It may run as often as it likes: a day that is paid costs one look and
  /// writes nothing. What the day before banked is paid first, as it is known
  /// when the day starts. A source that fails pays nothing and is no error; a
  /// registry, a key or a ledger that cannot be used is one. True is a run
  /// without an error.
  Future<bool> harvest({
    DateTime? now,
    void Function(String message)? onCredit,
    void Function(String message)? onError,
  }) async {
    final moment = now ?? clock();
    final fail = onError ?? log;
    final List<Project> projects;
    try {
      projects = list();
    } on Exception catch (error) {
      fail('harvest registry unreadable: $error');
      return false;
    }
    final today = Day.of(moment);
    final chains = <Project, BalanceChain>{};
    var fine = true;
    for (var back = harvestDays - 1; back >= 0; back--) {
      final day = today - back;
      try {
        final project = activeAmong(projects, day);
        if (project == null) continue;
        final chain = chains[project] ??= BalanceChain(this, project, moment);
        await _harvestDay(chain, day, moment, onCredit);
      } on Exception catch (error) {
        if (error
            case FocusProjectException() ||
                LedgerException() ||
                FileSystemException()) {
          fail('harvest $day failed: $error');
          fine = false;
        } else {
          rethrow;
        }
      }
    }
    return fine;
  }

  Future<void> _harvestDay(
    BalanceChain chain,
    Day day,
    DateTime now,
    void Function(String message)? onCredit,
  ) async {
    final project = chain.project;
    final daily = project.dailyOn(day);
    final balance = await chain.on(day);
    final bank = balance.paidBank(daily);
    final own = balance.paidOwn(daily);
    final added =
        await creditTo(project, day, bank, now: now, carry: true) +
        await creditTo(project, day, own, now: now);
    if (added == 0) return;
    onCredit?.call(
      'credited $added min to ${project.id} on $day '
      '(total ${balance.counted(daily)}, $bank from the bank)',
    );
  }
}
