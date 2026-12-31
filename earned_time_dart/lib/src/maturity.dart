import 'dart:io';

import 'package:earned_time/src/core.dart';
import 'package:earned_time/src/evidence.dart';
import 'package:earned_time/src/focus.dart';
import 'package:earned_time/src/ledger.dart';
import 'package:earned_time/src/policy.dart';
import 'package:python_compat/python_compat.dart';

/// How far to trust a gate.
enum Level {
  /// It never paid, or kuhy has not confirmed a real session: be lenient.
  fresh('new'),

  /// It pays, but not for long enough.
  maturing('maturing'),

  /// It works: be strict with "just grant me the points".
  mature('mature');

  const Level(this.text);

  /// Its name in the output.
  final String text;
}

/// On how many days a mature gate has paid.
const int matureMinCreditDays = 14;

/// How many days ago a mature gate paid first.
const int matureMinAgeDays = 21;

/// The verdict on one gate, and what it rests on.
class Maturity {
  /// See the fields.
  const Maturity({
    required this.name,
    required this.level,
    required this.reasons,
    required this.creditDays,
    required this.creditRows,
    required this.firstCredit,
    required this.lastCredit,
    required this.confirmedOn,
    required this.penaltyFrom,
    required this.penaltyStart,
    required this.checked,
  });

  /// The name of the earner.
  final String name;

  /// The verdict.
  final Level level;

  /// Why, for people.
  final List<String> reasons;

  /// The days with a real credit.
  final int creditDays;

  /// The real credits on them.
  final int creditRows;

  /// The first such day.
  final Day? firstCredit;

  /// The last such day.
  final Day? lastCredit;

  /// The day kuhy saw it work.
  final Day? confirmedOn;

  /// The day its cut is registered from.
  final Day? penaltyFrom;

  /// The day its cut really starts; null: no cut.
  final Day? penaltyStart;

  /// Whether the key and the ledger could be read.
  final bool checked;
}

/// The first day of the cut when no ledger was read; null for a pure bonus.
Day? confirmedStart(Earner earner) {
  final (from, confirmed) = (earner.penaltyFrom, earner.confirmedOn);
  if (from == null || confirmed == null) return from;
  return _later(from, confirmed + 1);
}

/// The first day of the cut of [earner], given its first real credit.
///
/// It never starts before the gate has paid. For a gate that kuhy confirmed,
/// a [firstCredit] of null delays nothing: deleting a ledger must not help. A
/// focus earner is never delayed either.
Day? penaltyStart(Earner earner, Day? firstCredit) {
  final start = confirmedStart(earner);
  if (start == null || earner is FocusEarner) return start;
  if (firstCredit == null) return earner.confirmedOn == null ? null : start;
  return _later(start, firstCredit + 1);
}

Day _later(Day a, Day b) => a >= b ? a : b;

/// Judges the gates by their ledgers.
extension MaturityReader on EarnedTime {
  /// The verdict on [earner] as of [day], today by default.
  Maturity maturity(Earner earner, File ledger, File keyFile, [Day? day]) {
    matchOf(earner);
    final target = day ?? today;
    final reasons = <String>[];
    final found = creditHistory(earner, ledger, keyFile, target, reasons);
    final days = found?.days ?? const [];
    final level = _level(days, earner, target, reasons);
    final first = days.firstOrNull;
    final start = penaltyStart(earner, first);
    reasons.add(_penaltyReason(earner, start, first, checked: found != null));
    return Maturity(
      name: earner.name,
      level: level,
      reasons: reasons,
      creditDays: days.length,
      creditRows: found?.rows ?? 0,
      firstCredit: first,
      lastCredit: days.lastOrNull,
      confirmedOn: earner.confirmedOn,
      penaltyFrom: earner.penaltyFrom,
      penaltyStart: start,
      checked: found != null,
    );
  }
}

Level _level(List<Day> days, Earner earner, Day target, List<String> reasons) {
  if (days.isEmpty) {
    reasons.add('no verified credit yet');
    return Level.fresh;
  }
  if (earner.confirmedOn == null) {
    reasons.add('no confirmed_on: kuhy has not confirmed a real session');
    return Level.fresh;
  }
  final age = target.since(days.first);
  if (days.length >= matureMinCreditDays && age >= matureMinAgeDays) {
    reasons.add(
      '${days.length} credit days >= $matureMinCreditDays and first '
      'credit $age days ago >= $matureMinAgeDays',
    );
    return Level.mature;
  }
  reasons.add(
    '${days.length}/$matureMinCreditDays credit days, first credit '
    '$age/$matureMinAgeDays days ago',
  );
  return Level.maturing;
}

String _penaltyReason(
  Earner earner,
  Day? start,
  Day? first, {
  required bool checked,
}) {
  final from = earner.penaltyFrom;
  if (earner.topup) return 'a top-up: nothing to cut, never penalised';
  if (from == null) return 'no penalty_from: a pure bonus';
  if (start == null) {
    return 'never paid out: no penalty (penalty_from $from)';
  }
  if (first == null) {
    final why = checked ? 'no verified credit' : 'could not check';
    return '$why but confirmed_on ${earner.confirmedOn ?? 'None'}: '
        'fail closed, penalty from $start';
  }
  if (start > from) return 'penalty delayed from $from to $start';
  return 'penalty from $start, as registered';
}
