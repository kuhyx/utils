import 'dart:math';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/src/model.dart';
import 'package:freedays/src/pool/records.dart';
import 'package:python_compat/python_compat.dart';

/// How many free days a calendar year gives. Unused days do not carry over.
const int defaultAnnualBudget = 35;

/// The free days of [year], oldest first.
List<Day> freeDaysInYear(Log log, int year) => [
  for (final day in daysWhere(log, isFreeRecord))
    if (day.year == year) day,
];

/// The free days after [reference], oldest first, past the end of its year.
List<Day> freeDaysAfter(Log log, Day reference) => [
  for (final day in daysWhere(log, isFreeRecord))
    if (day > reference) day,
];

/// The days of [year] that the budget pays for, oldest first.
///
/// These are the free days, and those that were given back after they came: to
/// clear Monday on Tuesday does not bring Monday back.
List<Day> spentDaysInYear(Log log, int year) => [
  for (final day in daysWhere(
    log,
    (record) => isFreeRecord(record) || isConsumedRecord(record),
  ))
    if (day.year == year) day,
];

/// How many days [year] has left, never below zero.
int remaining(Log log, int year, {int budget = defaultAnnualBudget}) =>
    max(0, budget - spentDaysInYear(log, year).length);
