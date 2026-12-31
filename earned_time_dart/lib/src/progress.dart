import 'dart:io';
import 'dart:math';

import 'package:earned_time/src/core.dart';
import 'package:earned_time/src/ledger.dart';
import 'package:earned_time/src/match.dart';
import 'package:earned_time/src/policy.dart';
import 'package:earned_time/src/registry.dart';
import 'package:python_compat/python_compat.dart';

/// How much of the day's plan is done, as the gate signed it.
typedef Progress = ({int done, int target});

final RegExp _digits = RegExp(r'^[0-9]{1,9}$');

int? _count(Object? raw) =>
    raw is String && _digits.hasMatch(raw) ? int.parse(raw) : null;

Progress? _fact(Row row, String source, Day day) {
  if (row['kind'] != 'progress') return null;
  final detail = row['detail'];
  if (detail is! Map<String, Object?> ||
      detail['source'] != source ||
      detail['for_day'] != '$day') {
    return null;
  }
  final done = _count(detail['done']);
  final target = _count(detail['target']);
  if (done == null || target == null || target == 0) return null;
  return (done: min(done, target), target: target);
}

/// Reads the signed `progress` rows: "done N of M for day D".
///
/// A null pays by the yes or no of the day, never more.
extension ProgressReader on EarnedTime {
  /// The progress of [earner] on [day]: the last good row of the [ledger].
  ///
  /// Both numbers come from one row, since a gate may change its target within
  /// a day. Null too for a gate that is off or that signs no progress.
  Progress? readProgress(
    Earner earner,
    File ledger,
    File keyFile,
    Day day, {
    bool gateOff = false,
  }) {
    final source = earner.progressSource;
    if (gateOff || source == null) return null;
    final key = readKey(keyFile);
    if (key == null) return null;
    final rows = readRows(
      ledger,
      label: earner.label,
      missingIsNo: earner.missingLedgerIsNo,
    );
    for (final row in rows?.reversed.whereType<Row>() ?? const <Row>[]) {
      final fact = _fact(row, source, day);
      if (fact != null && rowIsGenuine(row, key)) return fact;
    }
    return null;
  }

  /// The progress on [day] by earner name, for the ones that have any.
  ///
  /// [home] holds the ledgers; [gateOff] names the gates that are off.
  Map<String, Progress> progressMap(
    Day day,
    Directory home,
    File keyFile, {
    List<Earner>? among,
    Set<String> gateOff = const {},
  }) => {
    for (final item in among ?? earnersFor(day))
      if (item.ledger != null)
        item.name: ?readProgress(
          item,
          File('${home.path}/${item.ledger}'),
          keyFile,
          day,
          gateOff: gateOff.contains(item.name),
        ),
  };
}
