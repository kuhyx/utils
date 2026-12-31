import 'dart:io';
import 'dart:math' show min;

import 'package:earned_time/src/core.dart';
import 'package:earned_time/src/ledger.dart';
import 'package:earned_time/src/match.dart';
import 'package:earned_time/src/policy.dart';
import 'package:earned_time/src/quota.dart';
import 'package:earned_time/src/year_pace.dart';
import 'package:python_compat/python_compat.dart';

/// Questions about a whole day of a signed ledger: when, and how many.
///
/// Null means "could not check", as in [LedgerReader].
extension CreditReader on EarnedTime {
  /// When the work of [row] happened, in unix seconds; null if it has no time.
  double? creditTime(Earner earner, Row row) {
    final stamp = earner.match?.stamp;
    if (stamp != null) {
      if (row['detail'] case final Map<String, Object?> detail) {
        final seconds = pythonFloatOf(detail[stamp]);
        if (seconds != null) return seconds;
      }
    }
    final written = pythonInstantOf(row['created_at']);
    if (written != null) return secondsOf(written);
    log(
      '${earner.label} credit ${pythonJsonEncode(row['entry_id'])} '
      'has no usable time',
    );
    return null;
  }

  /// When the first credit that counts for [day] happened; null if none did.
  double? firstCreditAt(
    Earner earner,
    File ledger,
    File keyFile,
    Day day, {
    bool gateOff = false,
  }) {
    final rows = countingRows(
      earner,
      ledger,
      keyFile,
      dayWindow(day),
      gateOff: gateOff,
    );
    double? first;
    for (final row in rows ?? const <Row>[]) {
      final time = creditTime(earner, row);
      if (time != null && (first == null || time < first)) first = time;
    }
    return first;
  }

  /// How many units the genuine credits pay for [day].
  ///
  /// Rows that share an `entry_id` pay once, the least of them: writing a row
  /// again can never raise a credit.
  int? creditUnits(
    Earner earner,
    File ledger,
    File keyFile,
    Day day, {
    bool gateOff = false,
  }) {
    final rows = countingRows(
      earner,
      ledger,
      keyFile,
      dayWindow(day),
      gateOff: gateOff,
    );
    if (rows == null) return null;
    final total = _sum(earner, rows);
    if (earner.match == tutorMatch && day >= paceFrom) {
      final quota = tutorQuotaOn(ledger, keyFile, day);
      if (quota == null) return null;
      final most = earner.fullUnits;
      return quota == 0 ? most : earner.capped(total * most ~/ quota);
    }
    return earner.match?.dayUnits?.call(earner, total, day, lock) ?? total;
  }

  /// The units of each day from [start] to [end], not scaled; days without a
  /// credit are left out.
  Map<Day, int>? dailyMinutes(
    Earner earner,
    File ledger,
    File keyFile,
    Day start,
    Day end,
  ) {
    final rows = countingRows(earner, ledger, keyFile, (
      start: dayWindow(start).start,
      end: dayWindow(end).end,
    ));
    if (rows == null) return null;
    final byDay = <Day, List<Row>>{};
    for (final row in rows) {
      final day = dayOfSeconds(creditTime(earner, row) ?? 0);
      if (day != null) byDay.putIfAbsent(day, () => []).add(row);
    }
    return byDay.map((day, found) => MapEntry(day, _sum(earner, found)));
  }

  /// The minutes the tutor's full reward takes on [day].
  ///
  /// From [paceFrom] this is what the year still asks for, read from the
  /// earlier days of the [ledger]. Before it, the quota of the weekday.
  int? tutorQuotaOn(File ledger, File keyFile, Day day) {
    if (day < paceFrom) return tutorQuotaFor(day);
    if (day == paceFrom) return askOn(const {}, day);
    final totals = dailyMinutes(tutor, ledger, keyFile, paceFrom, day - 1);
    return totals == null ? null : askOn(totals, day);
  }
}

int _sum(Earner earner, Iterable<Row> rows) {
  final units = earner.match?.rowUnits;
  final byId = <Object, int>{};
  for (final row in rows) {
    final paid = units == null ? 1 : units(row) ?? 0;
    // A row without an id gets a key of its own: each one pays.
    final id = switch (row['entry_id']) {
      null => Object(),
      final List<Object?> odd => (pythonJsonEncode(odd),),
      final Map<String, Object?> odd => (pythonJsonEncode(odd),),
      final Object id => id,
    };
    byId.update(id, (before) => min(before, paid), ifAbsent: () => paid);
  }
  return byId.values.fold(0, (sum, paid) => sum + paid);
}
