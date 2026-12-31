import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/day_pool.dart';
import 'package:freedays/freedays.dart' show FreeDays;
import 'package:python_compat/python_compat.dart';
import 'package:sickdays/src/errors.dart';
import 'package:sickdays/src/locker.dart';

/// The state of a sick day in the log.
const String stateSick = 'sick';

/// A sick day, or one that was removed.
class SickDay {
  /// The entry of [day].
  const SickDay({
    required this.day,
    required this.isSick,
    this.actor = '',
    this.keep = const {},
  });

  /// The date.
  final Day day;

  /// Whether it is a sick day now.
  final bool isSick;

  /// The device that changed it last.
  final String actor;

  /// The lockers that stay active on it; none when it is not sick.
  final Set<Locker> keep;
}

/// The pool of sick days: no budget and no reason, only today or later.
///
/// A gate needs one call: `if (await SickDays().standsDown(Locker.diet))
/// return;`. It reads one local file, never the network, and never throws: when
/// the pool cannot be read, the locks apply.
class SickDays {
  /// The pool of this person, or the one in [directory].
  ///
  /// [isFreeDay] tells whether a day is in the pool of free days, and throws
  /// when it cannot tell. By default that pool is read from its own folder.
  SickDays({
    Directory? directory,
    DateTime Function() clock = DateTime.now,
    void Function(String line)? log,
    Future<bool> Function(Day day)? isFreeDay,
  }) : pool = DayPool(
         app: 'sickdays',
         kind: 'sick-day',
         fileName: 'sick_days.json',
         directory: directory,
         clock: clock,
         log: log,
       ),
       isFreeDay = isFreeDay ?? _freeDayReader(clock, log);

  /// The files and the sync of the pool.
  final DayPool pool;

  /// Whether a day is in the pool of free days, so that it cannot be sick.
  ///
  /// It throws, by default a [ConflictCheckUnavailableException], when it
  /// cannot tell: that must not pass as "not free".
  final Future<bool> Function(Day day) isFreeDay;

  /// Whether [day], today by default, is a sick day.
  Future<bool> isSickDay([Day? day]) async => await _sickRecord(day) != null;

  /// Whether [locker] is off on [day], today by default.
  ///
  /// It is when the day is sick and does not keep the locker.
  Future<bool> standsDown(Locker locker, [Day? day]) async =>
      switch (await _sickRecord(day)) {
        final record? => !readKeep(record, pool.log).contains(locker),
        null => false,
      };

  /// The lockers that [day], today by default, keeps; none when it is not sick.
  Future<Set<Locker>> keptLockers([Day? day]) async =>
      switch (await _sickRecord(day)) {
        final record? => readKeep(record, pool.log),
        null => const {},
      };

  /// Every sick day, oldest first, past days too.
  Future<List<SickDay>> sickDays() async => [
    for (final record in (await pool.read()).values)
      if (hasState(record, stateSick))
        if (dayOf(record) case final day?)
          SickDay(
            day: day,
            isSick: true,
            actor: textField(record, 'actor'),
            keep: readKeep(record, pool.log),
          ),
  ]..sort((a, b) => a.day.compareTo(b.day));

  Future<Record?> _sickRecord(Day? day) async {
    final record = (await pool.read())['${day ?? pool.today}'];
    return record != null && hasState(record, stateSick) ? record : null;
  }

  /// Makes [day] a sick day: every locker outside [keep] stands down.
  ///
  /// It throws a [SickDayException] when a rule forbids it, and an
  /// [UnreadablePoolException] when the pool is broken.
  Future<SickDay> add(Day day, {Set<Locker> keep = const {}}) async {
    _refusePast(day, 'added');
    final log = await pool.readStrict();
    final existing = log['$day'];
    if (existing != null && hasState(existing, stateSick)) {
      throw AlreadySickException('$day is already a sick day');
    }
    if (await isFreeDay(day)) {
      throw FreeDayConflictException(
        "$day is a free day -- release it with 'freedays release' "
        'before marking it sick',
      );
    }
    return await _write('add', log, day, isSick: true, keep: keep);
  }

  /// Makes [day] a normal day again; it throws as [add] does.
  Future<SickDay> remove(Day day) async {
    _refusePast(day, 'removed');
    final log = await pool.readStrict();
    _requireSick(log, day);
    return await _write('remove', log, day, isSick: false);
  }

  /// Replaces the lockers that the sick day [day] keeps; it throws as [add].
  ///
  /// The state stays on its own clock. Else this change could make a day sick
  /// again that another device removed meanwhile.
  Future<SickDay> setKept(Day day, Set<Locker> keep) async {
    _refusePast(day, 'changed');
    final log = await pool.readStrict();
    final existing = _requireSick(log, day);
    final node = await pool.actorId();
    final clock = _tick(log, node, existing);
    log['$day'] = Record(
      id: existing.id,
      fields: {
        ...existing.fields,
        'keep': (keepWire(keep), clock),
        'actor': (node, clock),
      },
      deleted: existing.deleted,
      deletedHlc: existing.deletedHlc,
    );
    await pool.write(log);
    await _record('keep', day, node, keep);
    return SickDay(day: day, isSick: true, actor: node, keep: keep);
  }

  /// Writes old sick days, past ones too, and returns those it wrote.
  ///
  /// This is only for moving the history of another program here, so it does
  /// not ask the pool of free days. A day that is sick already is skipped.
  Future<List<Day>> importLegacy(Iterable<Day> days) async {
    final log = await pool.readStrict();
    final wanted = [
      for (final day in days.toSet().toList()..sort())
        if (log['$day'] case final old
            when old == null || !hasState(old, stateSick))
          day,
    ];
    for (final day in wanted) {
      await _write('import', log, day, isSick: true);
    }
    return wanted;
  }

  void _refusePast(Day day, String verb) {
    if (day < pool.today) {
      throw PastDateException(
        '$day has already passed -- sick days can only be $verb '
        'for today or later',
      );
    }
  }

  Record _requireSick(Log log, Day day) {
    final record = log['$day'];
    if (record != null && hasState(record, stateSick)) return record;
    throw NotSickException('$day is not a sick day');
  }

  /// The next clock of [node], later than all it wrote and than [existing].
  ///
  /// So a write beats what it changes, also when the clock of the other device
  /// runs ahead. A keep older than its state would count as none.
  Hlc _tick(Log log, String node, Record? existing) {
    var latest = latestClock(log, node);
    for (final (_, clock) in existing?.fields.values ?? const <Field>[]) {
      if (latest == null || clock > latest) latest = clock;
    }
    return pool.tick(node, latest);
  }

  Future<SickDay> _write(
    String action,
    Log log,
    Day day, {
    required bool isSick,
    Set<Locker> keep = const {},
  }) async {
    final node = await pool.actorId();
    // Always with a keep, so one from before a removal cannot come back.
    log['$day'] = recordOf(day, {
      'state': isSick ? stateSick : cleared,
      'actor': node,
      'keep': keepWire(keep),
    }, _tick(log, node, log['$day']));
    await pool.write(log);
    await _record(action, day, node, action == 'add' ? keep : null);
    return SickDay(day: day, isSick: isSick, actor: node, keep: keep);
  }

  Future<void> _record(
    String action,
    Day day,
    String actor,
    Set<Locker>? keep,
  ) => pool.recordEvent(
    action,
    day,
    actor: actor,
    more: {if (keep != null) 'keep': keepWire(keep)},
  );
}

/// Reads the pool of free days; it throws when that pool is broken.
Future<bool> Function(Day day) _freeDayReader(
  DateTime Function() clock,
  void Function(String line)? log,
) {
  final pool = FreeDays(clock: clock, log: log).pool;
  return (day) async {
    try {
      final record = (await pool.readStrict())['$day'];
      return record != null && hasState(record, 'free');
    } on UnreadablePoolException catch (error) {
      throw ConflictCheckUnavailableException(
        'cannot check the free-day pool ($error), '
        'so the sick day was not added',
      );
    }
  };
}
