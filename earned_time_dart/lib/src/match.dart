import 'dart:math';

import 'package:earned_time/src/cs2_lock.dart';
import 'package:earned_time/src/policy.dart';
import 'package:earned_time/src/quota.dart';
import 'package:python_compat/python_compat.dart';

/// One row of a ledger, as its JSON gives it.
typedef Row = Map<String, Object?>;

/// The unix seconds a day starts and ends at, both inside it.
typedef Window = ({double start, double end});

/// Where the library writes a warning, one line at a time.
typedef Log = void Function(String message);

/// Which genuine ledger rows count for a day, and how many units they pay.
class CreditMatch {
  /// A rule; only [counts] is needed.
  const CreditMatch(
    this.counts, {
    this.stamp,
    this.rowUnits,
    this.dayUnits,
    this.rowKinds = const {'credit'},
    this.paidDayKinds,
  });

  /// Whether a row that passed the signature check counts for the window.
  final bool Function(Row row, Window window, Log log) counts;

  /// The `detail` field with the unix second the work happened at.
  ///
  /// Null (Anki's day key): the row's `created_at` tells the time.
  final String? stamp;

  /// How many units one row pays; null: 1 a row, as for the workout.
  ///
  /// Never read `detail.minutes` for all gates: book-guard's is a string and
  /// means something else.
  final int? Function(Row row)? rowUnits;

  /// How the summed units of a day become the units it pays; null: unchanged.
  final int Function(Earner earner, int units, Day day, LockReader lock)?
  dayUnits;

  /// The kinds of row [counts] is asked about.
  final Set<String> rowKinds;

  /// The fewer kinds that count while the gate is on; null: [rowKinds].
  ///
  /// A LeetCode credit is one unit of a price that may be 5, so only the
  /// charge that covers the whole price earns. On a free day there is no
  /// price, and [rowKinds] applies again.
  final Set<String>? paidDayKinds;
}

/// Whether [raw] is a unix time inside [window]; null if it is no number.
bool? _within(Object? raw, Window window) {
  final stamp = pythonFloatOf(raw);
  if (stamp == null) return null;
  return window.start <= stamp && stamp <= window.end;
}

Map<String, Object?>? _detail(Row row) => switch (row['detail']) {
  final Map<String, Object?> detail => detail,
  _ => null,
};

bool _onItsDay(Object? named, Window window) =>
    named == dayOfSeconds(window.start).toString();

String _name(Row row) => pythonJsonEncode(row['entry_id']);

/// The most minutes one row can carry: more would overflow a sum.
const int _most = 1 << 40;

int? _positive(Object? raw) => switch (raw) {
  final int minutes when minutes >= 1 => min(minutes, _most),
  final BigInt minutes when minutes > BigInt.zero => _most,
  _ => null,
};

/// A solve counts on the day LeetCode accepted it (`submitted_at`).
///
/// `day` is the date of the run that found it, so it is only the fallback for
/// a row without a usable time. A `charge` from credits in the bank counts for
/// the day it names: working ahead must not lose the bonus.
const CreditMatch leetcodeMatch = CreditMatch(
  _leetcode,
  stamp: 'submitted_at',
  rowKinds: {'credit', 'charge'},
  paidDayKinds: {'charge'},
);

bool _leetcode(Row row, Window window, Log log) {
  final detail = _detail(row);
  if (row['kind'] == 'charge') {
    return detail != null &&
        detail['source'] == 'leetcode' &&
        _onItsDay(row['day'], window);
  }
  final raw = detail?['submitted_at'];
  if (raw != null) {
    final landed = _within(raw, window);
    if (landed != null) return landed;
    log(
      'LeetCode credit ${_name(row)} has a bad submitted_at '
      '(${pythonStrOf(raw)}): its day key is used',
    );
  }
  return _onItsDay(row['day'], window);
}

/// A reading credit counts if it earned the bonus and ended in the window.
const CreditMatch readingMatch = CreditMatch(_reading, stamp: 'ended_at');

bool _reading(Row row, Window window, Log log) {
  final detail = _detail(row);
  if (detail == null || detail['bonus'] != '1') return false;
  final landed = _within(detail['ended_at'], window);
  if (landed == null) {
    log('reading credit ${_name(row)} has no usable ended_at');
  }
  return landed ?? false;
}

/// An Anki credit counts on the Anki day it names (`detail.anki_day`).
const CreditMatch ankiMatch = CreditMatch(_anki);

bool _anki(Row row, Window window, Log log) {
  final detail = _detail(row);
  return detail != null && _onItsDay(detail['anki_day'], window);
}

/// A workout counts when it ended in the window.
///
/// A `rest_day` row counts for the day it names, and only if it was declared
/// before that day began: later it is a skipped workout, not a rest day.
const CreditMatch workoutMatch = CreditMatch(_workout, stamp: 'completed_at');

bool _workout(Row row, Window window, Log log) {
  final detail = _detail(row);
  if (detail == null) return false;
  if (detail['source'] == 'rest_day') {
    if (!_onItsDay(row['day'], window)) return false;
    final declared = pythonFloatOf(detail['declared_at']);
    if (declared == null || declared >= window.start) {
      log(
        'rest-day credit ${_name(row)} was not declared before its day '
        '(declared_at ${pythonStrOf(detail['declared_at'])}): not counted',
      );
      return false;
    }
    return true;
  }
  final landed = _within(detail['completed_at'], window);
  if (landed == null) {
    log('workout credit ${_name(row)} has no usable completed_at');
  }
  return landed ?? false;
}

/// What a tutor row without `detail.minutes` pays: one old 15-minute block.
const int legacyTutorMinutes = 15;

/// The minutes a tutor row pays; null if `detail.minutes` is there but bad.
int? tutorMinutes(Row row) {
  final detail = _detail(row);
  if (detail == null || !detail.containsKey('minutes')) {
    return legacyTutorMinutes;
  }
  return _positive(detail['minutes']);
}

/// A tutor credit counts on the day it ended, for the minutes it carries.
const CreditMatch tutorMatch = CreditMatch(
  _tutor,
  stamp: 'ended_at',
  rowUnits: tutorMinutes,
  dayUnits: tutorDayUnits,
);

bool _tutor(Row row, Window window, Log log) {
  if (tutorMinutes(row) == null) {
    log('tutor credit ${_name(row)} has bad minutes');
    return false;
  }
  final landed = _within(_detail(row)?['ended_at'], window);
  if (landed == null) log('tutor credit ${_name(row)} has no usable ended_at');
  return landed ?? false;
}

/// The minutes a focus row pays: `detail.minutes`, null if it is bad.
int? focusMinutes(Row row) => _positive(_detail(row)?['minutes']);

/// A focus credit counts on the day of `detail.ended_at`, else on its `day`.
const CreditMatch focusMatch = CreditMatch(
  _focus,
  stamp: 'ended_at',
  rowUnits: focusMinutes,
);

bool _focus(Row row, Window window, Log log) {
  if (focusMinutes(row) == null) {
    log('focus credit ${_name(row)} has bad minutes');
    return false;
  }
  return _within(_detail(row)?['ended_at'], window) ??
      _onItsDay(row['day'], window);
}

/// The minutes the game verified (`detail.active_min`); null if it is bad.
///
/// Never `detail.minutes`: that is how long the drill was meant to be.
int? cs2Minutes(Row row) => _positive(_detail(row)?['active_min']);

/// A CS2 credit counts on its `day`: the day the session started.
///
/// cs2-guard sums a day the same way, so its lock and the reward agree.
const CreditMatch cs2Match = CreditMatch(
  _cs2,
  stamp: 'ended_at',
  rowUnits: cs2Minutes,
  dayUnits: cs2DayUnits,
);

bool _cs2(Row row, Window window, Log log) {
  if (cs2Minutes(row) == null) {
    log('cs2 credit ${_name(row)} has bad active_min');
    return false;
  }
  return _onItsDay(row['day'], window);
}
