import 'dart:io';

import 'package:earned_time/src/core.dart';
import 'package:earned_time/src/match.dart';
import 'package:earned_time/src/policy.dart';
import 'package:earned_time/src/review.dart';
import 'package:python_compat/python_compat.dart';

/// The whole local [day] as unix seconds; its real length on a clock change.
Window dayWindow(Day day) =>
    (start: secondsOf(day.start), end: secondsOf(day.end));

/// From midnight to [now]: where a credit of today must fall.
///
/// Midnight has the zone offset of [now], as in the Python twin: on the day
/// the clock changes it is an hour off.
Window windowUpTo(DateTime now) {
  final local = now.toLocal();
  final midnight = DateTime.utc(
    local.year,
    local.month,
    local.day,
  ).subtract(local.timeZoneOffset);
  return (start: secondsOf(midnight), end: secondsOf(local));
}

/// Reads the signed ledgers.
///
/// Null always means "could not check", never "no": the caller then pays
/// nothing, and the log says why.
extension LedgerReader on EarnedTime {
  /// The signing key; null if it is unreadable or empty.
  List<int>? readKey(File keyFile) {
    final List<int> raw;
    try {
      raw = keyFile.readAsBytesSync();
    } on FileSystemException catch (error) {
      log('Cannot read the integrity key at ${keyFile.path} ($error)');
      return null;
    }
    bool isSpace(int byte) => byte == 32 || (byte >= 9 && byte <= 13);
    var start = 0;
    var end = raw.length;
    while (start < end && isSpace(raw[start])) {
      start++;
    }
    while (end > start && isSpace(raw[end - 1])) {
      end--;
    }
    if (start == end) {
      log('Integrity key at ${keyFile.path} is empty');
      return null;
    }
    return raw.sublist(start, end);
  }

  /// The `entries` of a [ledger]; null if they cannot be read.
  ///
  /// With [missingIsNo], a ledger that is not there has no entries: its gate
  /// may never have run.
  List<Object?>? readRows(
    File ledger, {
    required String label,
    required bool missingIsNo,
  }) {
    final Object? raw;
    try {
      raw = pythonJsonDecodeBytes(ledger.readAsBytesSync());
    } on PathNotFoundException catch (error) {
      if (missingIsNo) return const [];
      log('Cannot read the $label ledger at ${ledger.path} ($error)');
      return null;
    } on FileSystemException catch (error) {
      log('Cannot read the $label ledger at ${ledger.path} ($error)');
      return null;
    } on FormatException catch (error) {
      log(
        '$label ledger at ${ledger.path} is not valid JSON '
        '(${error.message})',
      );
      return null;
    }
    if (raw case {'entries': final List<Object?> rows}) return rows;
    log('$label ledger at ${ledger.path} has no entries array');
    return null;
  }

  /// The genuine rows that count for [earner] in [window].
  ///
  /// [gateOff] says that the gate is off today. A caller that forgets it gets
  /// no bonus for a day that is paid in part. An [earner] without a match
  /// throws an [ArgumentError]: only the caller has its answer.
  Iterable<Row>? countingRows(
    Earner earner,
    File ledger,
    File keyFile,
    Window window, {
    bool gateOff = false,
  }) {
    final match = matchOf(earner);
    final key = readKey(keyFile);
    if (key == null) return null;
    final rows = readRows(
      ledger,
      label: earner.label,
      missingIsNo: earner.missingLedgerIsNo,
    );
    if (rows == null) return null;
    if (earner is ReviewEarner) {
      return paidReviews(earner, ledger, key, rows, window);
    }
    final kinds = gateOff
        ? match.rowKinds
        : match.paidDayKinds ?? match.rowKinds;
    return rows.whereType<Row>().where(
      (row) =>
          kinds.contains(row['kind']) &&
          rowIsGenuine(row, key) &&
          match.counts(row, window, log),
    );
  }

  /// Whether the [ledger] holds a genuine credit that counts today.
  bool? doneToday(
    Earner earner,
    File ledger,
    File keyFile, {
    DateTime? now,
    bool gateOff = false,
  }) => countingRows(
    earner,
    ledger,
    keyFile,
    windowUpTo(now ?? clock()),
    gateOff: gateOff,
  )?.isNotEmpty;
}

/// The match of [earner]; an [ArgumentError] if it has none.
CreditMatch matchOf(Earner earner) =>
    earner.match ??
    (throw ArgumentError.value(
      earner.name,
      'earner',
      'has no shared reader; supply its answer',
    ));
