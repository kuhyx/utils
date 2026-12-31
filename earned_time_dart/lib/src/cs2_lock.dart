import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';

/// One day as the lock of cs2-guard sees it.
class LockDay {
  /// A day that asks for [asks] minutes and still wants [owed].
  const LockDay(this.asks, this.owed);

  /// The minutes the day asks for, drills and games.
  final int asks;

  /// The minutes it still wants after his play and the bank; 0: done.
  final int owed;
}

/// Asks the lock about a day; null if it gives no usable answer.
typedef LockReader = LockDay? Function(Day day);

String? _guardCommand() {
  final environment = Platform.environment;
  final folders = (environment['PATH'] ?? '').split(':');
  final home = environment['HOME'];
  for (final folder in folders) {
    if (folder.isEmpty) continue;
    final path = '$folder/cs2-guard';
    final stat = FileStat.statSync(path);
    if (stat.type == FileSystemEntityType.file && stat.mode & 0x49 != 0) {
      return path;
    }
  }
  final local = '$home/.local/bin/cs2-guard';
  return home != null && File(local).existsSync() ? local : null;
}

/// What `cs2-guard owed` says of [day]; null for no guard or any failure.
///
/// The lock's quota moves with the week's drill hours and the bank, so only
/// the lock knows it. It has 10 seconds to answer.
LockDay? lockDay(Day day) {
  final command = _guardCommand();
  if (command == null) return null;
  try {
    final done = Process.runSync('timeout', [
      '-s',
      'KILL',
      '10',
      command,
      'owed',
      '--day',
      '$day',
      '--days',
      '1',
    ], stdoutEncoding: null);
    if (done.exitCode != 0) return null;
    return parseLockDay(utf8.decode(done.stdout as List<int>), day);
  } on ProcessException {
    return null;
  } on FormatException {
    return null;
  }
}

/// The row of [day] in the JSON that `cs2-guard owed` prints.
LockDay? parseLockDay(String text, Day day) {
  final Object? rows;
  try {
    rows = pythonJsonDecode(text);
  } on FormatException {
    return null;
  }
  if (rows is! List<Object?>) return null;
  for (final row in rows) {
    if (row is! Map<String, Object?> || row['day'] != '$day') continue;
    return switch ((row['asks'], row['owed'])) {
      (final int asks, final int owed) when asks >= 0 && owed >= 0 => LockDay(
        asks,
        owed,
      ),
      _ => null,
    };
  }
  return null;
}
