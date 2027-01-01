import 'dart:io';
import 'dart:math' show min;

import 'package:focus_project/src/errors.dart';
import 'package:focus_project/src/files.dart';
import 'package:focus_project/src/interval.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:python_compat/lock.dart';
import 'package:python_compat/python_compat.dart';

const List<int> _blank = [0x20, 0x09, 0x0a, 0x0d, 0x0b, 0x0c];

/// The signed ledger that the `focus` earner of earned_time reads.
///
/// A row pays `detail.minutes`. Its id ends in the minutes of the day after
/// it, so no two rows are for the same minutes. Only the harvester writes.
extension CreditLedger on FocusProjects {
  /// The key of the ledger; null, with a warning, if it cannot be read.
  List<int>? signingKey() {
    final List<int> bytes;
    try {
      bytes = keyFile.readAsBytesSync();
    } on FileSystemException catch (error) {
      log('signing key ${keyFile.path} unreadable: $error');
      return null;
    }
    final start = bytes.indexWhere((byte) => !_blank.contains(byte));
    if (start < 0) return null;
    final end = bytes.lastIndexWhere((byte) => !_blank.contains(byte));
    return bytes.sublist(start, end + 1);
  }

  /// Pays [day] up to [total] minutes, and returns the minutes it added.
  ///
  /// [carry] pays what the day before banked; such rows are counted apart. It
  /// writes nothing if the ledger pays [total] already. Throws a
  /// [LedgerException] rather than pay nothing in silence.
  Future<int> creditTo(
    Project project,
    Day day,
    int total, {
    DateTime? now,
    bool carry = false,
  }) async {
    final key = signingKey();
    if (key == null) {
      throw LedgerException('signing key ${keyFile.path} unreadable');
    }
    final ledger = file('ledger.json');
    return await withLock(file('ledger.lock').path, () async {
      int paidIn(List<Object?> rows) =>
          _paidMinutes(rows, key, project.id, day, carry: carry);
      final rows = readLedger(ledger);
      final paid = paidIn(rows);
      if (total <= paid) return 0;
      final row = _signedRow(
        project.id,
        day,
        total: total,
        minutes: total - paid,
        key: key,
        now: secondsOf(now ?? clock()),
        carry: carry,
        isFirst: paid == 0,
      );
      final id = row['entry_id'];
      if (rows.any((old) => old is Map && old['entry_id'] == id)) {
        throw LedgerException('entry_id $id already present but unverified');
      }
      replaceFile(
        ledger,
        pythonJsonEncode({
          'version': 1,
          'entries': [...rows, row],
        }, indent: 1),
      );
      if (paidIn(readLedger(ledger)) != total) {
        throw LedgerException('row $id not found verified on read-back');
      }
      return total - paid;
    });
  }
}

/// The rows of a ledger; none if there is no file.
///
/// Throws a [LedgerException] for a file that is no ledger.
List<Object?> readLedger(File ledger) {
  final Object? json;
  try {
    if (!ledger.existsSync()) return [];
    json = pythonJsonDecodeBytes(ledger.readAsBytesSync());
  } on Exception catch (error) {
    throw LedgerException('${ledger.path} is unreadable: $error');
  }
  final rows = json is Map<String, Object?> ? json['entries'] : null;
  return rows is List<Object?>
      ? rows
      : throw LedgerException('${ledger.path} has no entries array');
}

/// What signed rows of one class have paid; a row that is there twice pays
/// once, at its smallest count.
int _paidMinutes(
  List<Object?> rows,
  List<int> key,
  String id,
  Day day, {
  required bool carry,
}) {
  final byId = <String, int>{};
  for (final row in rows) {
    if (row is! Map<String, Object?> || row['kind'] != 'credit') continue;
    final detail = row['detail'];
    if (detail is! Map<String, Object?>) continue;
    final minutes = detail['minutes'];
    if (minutes is int &&
        minutes >= 1 &&
        row['day'] == '$day' &&
        detail['project'] == id &&
        pythonTruthOf(detail['carry']) == carry &&
        rowIsGenuine(row, key)) {
      byId.update(
        pythonStrOf(row['entry_id']),
        (least) => min(least, minutes),
        ifAbsent: () => minutes,
      );
    }
  }
  return byId.values.fold(0, (sum, minutes) => sum + minutes);
}

Map<String, Object?> _signedRow(
  String id,
  Day day, {
  required int total,
  required int minutes,
  required List<int> key,
  required double now,
  required bool carry,
  required bool isFirst,
}) {
  final stem = '$id-${'$day'.replaceAll('-', '')}${carry ? '-carry' : ''}';
  final row = <String, Object?>{
    'kind': 'credit',
    'entry_id': carry && isFirst ? stem : '$stem-m$total',
    'day': '$day',
    'created_at': now,
    'detail': {
      'project': id,
      'minutes': minutes,
      'total': total,
      // When the last paid minute ended: never after the day.
      'ended_at': min(now, dayBounds(day).$2 - 1),
      if (carry) 'carry': true,
    },
  };
  return row..['hmac'] = rowSignature(row, key);
}
