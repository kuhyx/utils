import 'dart:io';

import 'package:holds/src/model.dart';
import 'package:holds/src/rules.dart';
import 'package:holds/src/store.dart' as store;
import 'package:holds/src/wall.dart';

/// The holds of this PC: questions fail closed, changes obey the ratchet.
class Holds {
  /// Uses the given file, else `$HOLDS_DATA`, else `~/.local/share/holds/holds.json`.
  ///
  /// [log] gets the reason when the file cannot be trusted (default: stderr).
  /// [clock] tells the time when a call has no `now`.
  Holds({
    this._file,
    void Function(String message)? log,
    DateTime Function()? clock,
    Map<String, String>? environment,
  }) : _log = log ?? stderr.writeln,
       _clock = clock ?? DateTime.now,
       _environment = environment ?? Platform.environment;

  final File? _file;
  final void Function(String) _log;
  final DateTime Function() _clock;
  final Map<String, String> _environment;

  File get _data => _file ?? store.defaultFile(_environment);

  DateTime _now(DateTime? now) => toWall(now ?? _clock());

  /// Fails closed: an untrustworthy file means no hold, so gates act normally.
  List<Hold> _safeLoad() {
    try {
      return store.load(_data);
    } on HoldsException catch (error) {
      _log('holds: ignoring hold file; gates behave as normal: $error');
      return [];
    }
  }

  static Hold? _activeAt(List<Hold> holds, DateTime wall) {
    Hold? first;
    for (final hold in holds.where((h) => h.containsWall(wall))) {
      if (first == null || hold.wallStart.isBefore(first.wallStart)) {
        first = hold;
      }
    }
    return first;
  }

  /// The hold that covers [now], or null; the earliest if hand edits overlap.
  Hold? active({DateTime? now}) => _activeAt(_safeLoad(), _now(now));

  /// Whether [gate] stands down at [now]. Contract v1: every gate does.
  bool covers(String gate, {DateTime? now}) => active(now: now) != null;

  /// When the active hold ends, else when the next one starts, else null.
  DateTime? nextChange({DateTime? now}) {
    final wall = _now(now);
    final holds = _safeLoad();
    final current = _activeAt(holds, wall);
    if (current != null) return current.end;
    DateTime? next;
    for (final hold in holds.where((h) => h.wallStart.isAfter(wall))) {
      if (next == null || hold.wallStart.isBefore(next)) next = hold.wallStart;
    }
    return next == null ? null : fromWall(next);
  }

  /// Declares a hold; throws a [HoldsException] on any ratchet violation.
  Hold add(DateTime start, DateTime end, String reason, {DateTime? now}) {
    final wall = _now(now);
    final (begin, finish) = (toWall(start), toWall(end));
    final file = _data;
    final existing = store.load(file);
    final clean = validate(existing, begin, finish, reason, wall);
    final hold = Hold.wall(
      id: makeId(existing, begin, clean),
      wallStart: begin,
      wallEnd: finish,
      reason: clean,
      wallCreated: wall,
    );
    store.save(file, [...existing, hold]);
    return hold;
  }

  /// Deletes a hold that has not started yet.
  void remove(String id, {DateTime? now}) {
    final wall = _now(now);
    final file = _data;
    final existing = store.load(file);
    final target = existing.where((h) => h.id == id).firstOrNull;
    if (target == null) throw HoldsException('unknown hold: $id');
    if (!target.wallStart.isAfter(wall)) {
      throw const HoldsException('hold already started; it cannot be removed');
    }
    store.save(file, [
      for (final hold in existing)
        if (hold.id != id) hold,
    ]);
  }
}
