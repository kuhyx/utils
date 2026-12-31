import 'dart:io';

import 'package:earned_time/src/core.dart';
import 'package:earned_time/src/credits.dart';
import 'package:earned_time/src/ledger.dart';
import 'package:earned_time/src/match.dart';
import 'package:earned_time/src/policy.dart';
import 'package:python_compat/python_compat.dart';

/// `detail.source` of a row that a person granted: the gate did not earn it.
const Set<String> manualSources = {'manual', 'manual_grant'};

/// Whether the source or the `entry_id` says a person granted [row].
bool isManual(Row row) {
  if (row['detail'] case {
    'source': final String source,
  } when manualSources.contains(source)) {
    return true;
  }
  final id = pythonStrOf(row['entry_id']);
  return id.startsWith('manual:') || id.startsWith('manual_grant:');
}

/// Whether [row] is a genuine credit that no person granted and that pays.
///
/// No match may loosen this part. A grant of the gate itself
/// (`detail.grant_of`) counts at `amount` 0 too: the gate worked that day.
bool realCredit(Object? row, List<int> key) =>
    row is Row &&
    row['kind'] == 'credit' &&
    rowIsGenuine(row, key) &&
    !isManual(row) &&
    _pays(row);

bool _pays(Row row) {
  if (!row.containsKey('amount')) return true;
  final amount = switch (row['amount']) {
    final bool yes => yes ? 1 : 0,
    final num number => number,
    final BigInt number => number.sign,
    _ => -1,
  };
  if (amount < 0) return false;
  if (amount != 0) return true;
  return switch (row['detail']) {
    {'grant_of': final String of} => of.isNotEmpty,
    _ => false,
  };
}

/// The real credits of a gate, by day.
extension EvidenceReader on EarnedTime {
  /// The day that the match of [earner] counts [row] for; null for none.
  Day? creditDay(Earner earner, Row row) {
    final match = matchOf(earner);
    final stamp = creditTime(earner, row);
    final detail = row['detail'];
    final candidates = {
      if (stamp != null) ?dayOfSeconds(stamp),
      ?Day.tryParse(pythonStrOf(row['day'])),
      if (detail is Map<String, Object?>)
        ?Day.tryParse(pythonStrOf(detail['anki_day'])),
    };
    for (final day in candidates) {
      if (match.counts(row, dayWindow(day), log)) return day;
    }
    return null;
  }

  /// The days up to [until] with a real credit, in order, and how many rows.
  ///
  /// An `entry_id` counts once. If the key or the [ledger] cannot be read, it
  /// adds the cause to [reasons] and gives null.
  ({List<Day> days, int rows})? creditHistory(
    Earner earner,
    File ledger,
    File keyFile,
    Day until,
    List<String> reasons,
  ) {
    final key = readKey(keyFile);
    if (key == null) {
      reasons.add('could not check: HMAC key ${keyFile.path} unreadable');
      return null;
    }
    final rows = readRows(
      ledger,
      label: earner.label,
      missingIsNo: earner.missingLedgerIsNo,
    );
    if (rows == null) {
      reasons.add('could not check: ledger ${ledger.path} unreadable');
      return null;
    }
    final days = <Day>{};
    final ids = <String>{};
    var paid = 0;
    for (final row in rows.whereType<Row>()) {
      if (!realCredit(row, key)) continue;
      final day = creditDay(earner, row);
      if (day == null || day > until) continue;
      final id = row['entry_id'];
      if (id != null && !ids.add(pythonJsonEncode(id))) continue;
      days.add(day);
      paid++;
    }
    return (days: days.toList()..sort(), rows: paid);
  }
}
