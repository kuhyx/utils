import 'dart:math';

import 'package:earned_time/src/cs2_lock.dart';
import 'package:earned_time/src/policy.dart';
import 'package:python_compat/python_compat.dart';

/// From this day the tutor's full reward takes fewer minutes on most days.
const Day tutorQuotaFrom = Day(2026, 10, 12);

/// The minutes the tutor's full reward takes, Monday to Sunday.
const List<int> tutorQuotaMinutes = [30, 15, 15, 15, 30, 50, 50];

/// A copy of cs2-guard's quota, Monday to Sunday, for when it cannot answer.
const List<int> cs2QuotaMinutes = [80, 40, 40, 40, 80, 130, 130];

/// From this day a day without verified CS2 minutes pays no CS2 units.
const Day cs2PlayedFrom = Day(2027, 1, 1);

/// The minutes the tutor's full reward takes on [day]; null before the quota.
int? tutorQuotaFor(Day day) =>
    day < tutorQuotaFrom ? null : tutorQuotaMinutes[day.weekday - 1];

/// The verified CS2 minutes the full reward takes on [day].
int cs2QuotaFor(Day day) => cs2QuotaMinutes[day.weekday - 1];

/// The units that [minutes] of tutoring pay on [day].
///
/// The day's sum is scaled, never one row, so rounding loses one unit at most.
int tutorDayUnits(Earner earner, int minutes, Day day, LockReader lock) {
  final quota = tutorQuotaFor(day);
  if (quota == null) return minutes;
  return earner.capped(minutes * _orElse(earner.maxUnits, quota) ~/ quota);
}

/// The units that [minutes] of CS2 pay on [day]: all once the lock is met.
///
/// The lock's own answer wins; without one the copied quota scales [minutes].
/// From [cs2PlayedFrom] a day without minutes pays 0, and a day the lock asks
/// nothing of (sick, free) scales on the copied quota too.
int cs2DayUnits(Earner earner, int minutes, Day day, LockReader lock) {
  final most = earner.fullUnits;
  final playedOnly = day >= cs2PlayedFrom;
  if (playedOnly && minutes <= 0) return 0;
  final answer = lock(day);
  if (answer == null || (playedOnly && answer.asks == 0)) {
    return earner.capped(minutes * most ~/ cs2QuotaFor(day));
  }
  if (answer.owed == 0) return most;
  final done = max(0, answer.asks - answer.owed);
  return earner.capped(done * most ~/ max(answer.asks, 1));
}

int _orElse(int? value, int other) =>
    value == null || value == 0 ? other : value;
