import 'dart:math';

import 'package:python_compat/python_compat.dart';

/// The first day the year's pace sets the tutor's quota.
const Day paceFrom = Day(2026, 12, 14);

/// The hours of tutoring a year asks for: about 41 minutes a day.
const int yearTargetHours = 250;

/// [yearTargetHours] in minutes.
const int yearTargetMinutes = yearTargetHours * 60;

/// The most one day may ask: the tutor writes at most 160 minutes a day.
const int askCapMinutes = 160;

const List<int> _byWeekday = [30, 15, 15, 15, 30, 50, 50];

int _weight(Day day) => _byWeekday[day.weekday - 1];

int _weights(Day start, Day end) {
  var total = 0;
  for (var left = end.since(start); left >= 0; left--) {
    total += _weight(end - left);
  }
  return total;
}

/// The minutes [year] asks for; its first year only from [paceFrom] on.
int yearTarget(int year) {
  if (year < paceFrom.year) return 0;
  if (year > paceFrom.year) return yearTargetMinutes;
  final end = Day(year, 12, 31);
  return yearTargetMinutes *
      _weights(paceFrom, end) ~/
      _weights(Day(year, 1, 1), end);
}

/// What each day from [paceFrom] to [until] asks for.
///
/// A day asks its share, by weekday weight, of what the year still needs. It
/// counts at most its ask; the days after it share what it left, and the year
/// after that. [totals] are the minutes each day paid. From [metFrom] on, each
/// day is taken to pay exactly its ask: that is the forecast.
Map<Day, int> yearAsks(Map<Day, int> totals, Day until, {Day? metFrom}) {
  final asks = <Day, int>{};
  var owed = 0;
  var rest = 0;
  for (var left = until.since(paceFrom); left >= 0; left--) {
    final day = until - left;
    if (day == paceFrom || (day.month == 1 && day.day == 1)) {
      owed = yearTarget(day.year) + max(0, owed);
      rest = _weights(day, Day(day.year, 12, 31));
    }
    final weight = _weight(day);
    // Rounded up.
    final share = (max(0, owed) * weight + rest - 1) ~/ rest;
    final ask = asks[day] = min(askCapMinutes, share);
    final met = metFrom != null && day >= metFrom;
    owed -= met ? ask : min(totals[day] ?? 0, ask);
    rest -= weight;
  }
  return asks;
}

/// What [day] asks for; null before [paceFrom].
int? askOn(Map<Day, int> totals, Day day) => yearAsks(totals, day)[day];
