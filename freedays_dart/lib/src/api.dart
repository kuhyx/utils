import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/src/budget.dart';
import 'package:freedays/src/errors.dart';
import 'package:freedays/src/model.dart';
import 'package:freedays/src/pool/audit.dart';
import 'package:freedays/src/pool/pool.dart';
import 'package:freedays/src/pool/records.dart';
import 'package:python_compat/python_compat.dart';

/// The pool of free days: one budget a year, and every gate obeys it.
///
/// A gate needs one call: `if (await FreeDays().isFreeDay()) return;`. It reads
/// one local file, never the network, and never throws: when the pool cannot
/// be read, the normal rules apply.
class FreeDays {
  /// The pool of this person, or the one in [directory].
  ///
  /// [isSickDay] tells whether a day is in the pool of sick days; by default
  /// that pool is read from its own folder.
  FreeDays({
    Directory? directory,
    DateTime Function() clock = DateTime.now,
    void Function(String line)? log,
    Future<bool> Function(Day day)? isSickDay,
    this.budget = defaultAnnualBudget,
  }) : pool = DayPool(
         app: 'freedays',
         kind: 'free-day',
         fileName: 'free_days.json',
         directory: directory,
         clock: clock,
         log: log,
       ),
       _isSickDay = isSickDay ?? _sickDayReader(clock, log);

  /// The files and the sync of the pool.
  final DayPool pool;

  /// How many days a year gives.
  final int budget;

  final Future<bool> Function(Day day) _isSickDay;

  /// The entry of [day] (today by default); null when no one touched it.
  Future<FreeDay?> lookup([Day? day]) async =>
      switch ((await pool.read())['${day ?? pool.today}']) {
        final record? => freeDayOf(record),
        null => null,
      };

  /// Whether the gates stand down on [day], today by default.
  Future<bool> isFreeDay([Day? day]) async =>
      switch ((await pool.read())['${day ?? pool.today}']) {
        final record? => isFreeRecord(record),
        null => false,
      };

  /// Takes [day] off, for every gate.
  ///
  /// It throws a [FreeDayException] when a rule forbids it, and an
  /// [UnreadablePoolException] when the pool is broken.
  Future<FreeDay> mark(Day day, {String reason = ''}) async {
    if (day < pool.today) {
      throw PastDateException(
        '$day has already passed -- free days are declared, not backdated',
      );
    }
    final log = await pool.readStrict();
    final existing = log['$day'];
    if (existing != null && isFreeRecord(existing)) {
      throw AlreadyFreeException('$day is already a free day');
    }
    if (await _isSickDay(day)) {
      throw SickDayConflictException(
        "$day is a sick day -- remove it with 'sickdays remove' "
        'before marking it free',
      );
    }
    if (remaining(log, day.year, budget: budget) == 0) {
      throw BudgetExhaustedException(
        'no free days left in ${day.year} -- all $budget are spent',
      );
    }
    return await _write(log, day, existing, isFree: true, reason: reason);
  }

  /// Gives [day] back. The budget gets it back only if it has not come yet.
  ///
  /// It throws a [NotFreeException] when the day is not free, and an
  /// [UnreadablePoolException] when the pool is broken.
  Future<FreeDay> release(Day day) async {
    final log = await pool.readStrict();
    final existing = log['$day'];
    if (existing == null || !isFreeRecord(existing)) {
      throw NotFreeException('$day is not a free day');
    }
    return await _write(log, day, existing, isFree: false);
  }

  Future<FreeDay> _write(
    Log log,
    Day day,
    Record? existing, {
    required bool isFree,
    String reason = '',
  }) async {
    final node = await pool.actorId();
    final entry = FreeDay(
      day: day,
      isFree: isFree,
      // A spent day stays spent. Near midnight two devices can disagree on
      // whether it came, and the one that is behind must not give it back.
      consumed:
          day <= pool.today || (existing != null && isConsumedRecord(existing)),
      actor: node,
      reason: reason,
    );
    final clock = pool.tick(node, latestClock(log, node));
    log['$day'] = recordOfFreeDay(entry, clock);
    await pool.write(log);
    await pool.recordEvent(
      isFree ? 'mark' : 'release',
      day,
      actor: node,
      more: {'reason': reason},
    );
    return entry;
  }

  /// The state of [year], this year by default.
  Future<Status> status({int? year}) async {
    final log = await pool.read();
    final today = pool.today;
    final wanted = year ?? today.year;
    final record = log['$today'];
    return Status(
      year: wanted,
      budget: budget,
      left: remaining(log, wanted, budget: budget),
      todayIsFree: record != null && isFreeRecord(record),
      upcoming: [
        for (final day in freeDaysInYear(log, wanted))
          if (day > today) day,
      ],
      taken: spentDaysInYear(log, wanted),
    );
  }
}

/// The state of the pool for one year.
class Status {
  /// The state of [year].
  const Status({
    required this.year,
    required this.budget,
    required this.left,
    required this.todayIsFree,
    required this.upcoming,
    required this.taken,
  });

  /// The year.
  final int year;

  /// How many days it gives.
  final int budget;

  /// How many days it has left.
  final int left;

  /// Whether the gates stand down today.
  final bool todayIsFree;

  /// The free days of the year that are still to come.
  final List<Day> upcoming;

  /// The days of the year that the budget paid for.
  final List<Day> taken;
}

/// Reads the pool of sick days, which has the same shape in its own folder.
///
/// The package `sickdays` depends on this one, so it cannot be called here.
Future<bool> Function(Day day) _sickDayReader(
  DateTime Function() clock,
  void Function(String line)? log,
) {
  final pool = DayPool(
    app: 'sickdays',
    kind: 'sick-day',
    fileName: 'sick_days.json',
    clock: clock,
    log: log,
  );
  return (day) async => switch ((await pool.read())['$day']) {
    final record? => hasState(record, 'sick'),
    null => false,
  };
}
