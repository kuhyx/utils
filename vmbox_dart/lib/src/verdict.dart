/// What happened to a guest, as this PC sees it.
///
/// A guest cannot report its own poweroff: the link dies with it. So the
/// verdict comes from two files that outlive it: the QMP events and the serial
/// log.
library;

import 'dart:convert';
import 'dart:io';

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/tools.dart';

/// The last stop in [lines] of a QMP event log: `guest-shutdown`, `hibernate`
/// (SUSPEND_DISK comes right before its SHUTDOWN), `guest-reset`, `panic`,
/// `host`, another reason as it is, or `none`.
String lastStop(Iterable<String> lines) {
  var kind = 'none';
  var toDisk = false;
  for (final line in lines) {
    final Object? message;
    try {
      message = jsonDecode(line.trim());
    } on FormatException {
      continue;
    }
    if (message is! Map<String, Object?>) continue;
    switch (message['event']) {
      case 'GUEST_PANICKED':
        kind = 'panic';
      case 'SUSPEND_DISK':
        toDisk = true;
      case 'SHUTDOWN':
        kind = _reason(message['data']);
        if (toDisk && kind == 'guest-shutdown') kind = 'hibernate';
        toDisk = false;
    }
  }
  return kind;
}

String _reason(Object? data) {
  if (data is! Map<String, Object?>) return 'host';
  final reason = data['reason'];
  if (reason is String && reason.isNotEmpty) return reason;
  return data['guest'] == true ? 'guest-shutdown' : 'host';
}

/// The bytes of the file at [path] as letters; none without a file.
String lettersOf(String path) {
  try {
    return latin1.decode(File(path).readAsBytesSync());
  } on FileSystemException {
    return '';
  }
}

/// The verdict on a sandbox.
extension BoxVerdict on Box {
  /// The lines of its event log.
  List<String> get eventLines {
    try {
      final bytes = File(events).readAsBytesSync();
      return linesOf(utf8.decode(bytes, allowMalformed: true));
    } on FileSystemException {
      return const [];
    }
  }

  /// The last stop in its event log after the first [skip] lines.
  String stopAfter(int skip) => lastStop(eventLines.skip(skip));

  /// Says what happened in the boot that wrote [log], a serial log, by the
  /// events after the first [skip]; an older boot wrote those. The code:
  /// 0 clean poweroff, 3 dirty, 4 rebooted, 5 panic, 6 stopped from outside,
  /// 7 still running, 8 hibernated.
  Future<int> verdict(String log, int skip) async {
    final kind = stopAfter(skip);
    switch (kind) {
      case 'guest-shutdown':
        if (lettersOf(log).contains(poweroffMarker)) {
          await ok(
            'VERDICT: clean poweroff -- guest powered itself off '
            "and reached '$poweroffMarker'",
          );
          return 0;
        }
        await warn(
          'VERDICT: DIRTY shutdown -- the VM stopped, '
          'but the serial log never reached',
        );
        await warn(
          "         '$poweroffMarker'; the sequence was cut short (see $log)",
        );
        return 3;
      case 'hibernate':
        await ok(
          'VERDICT: hibernated -- the guest entered ACPI S4 '
          '(QMP SUSPEND_DISK)',
        );
        return 8;
      case 'guest-reset':
        await warn(
          'VERDICT: REBOOTED, did not power off '
          '-- the guest reset instead of halting',
        );
        return 4;
      case 'panic':
        await warn(
          'VERDICT: KERNEL PANIC '
          '-- the guest crashed rather than shutting down',
        );
        return 5;
    }
    if (kind != 'none' && !kind.startsWith('host')) {
      await warn("VERDICT: unrecognised shutdown reason '$kind'");
      return 6;
    }
    if (isRunning) {
      await ok('VERDICT: still running (no shutdown event)');
      return 7;
    }
    await warn(
      'VERDICT: stopped without a guest shutdown event '
      '(host-initiated or killed)',
    );
    return 6;
  }
}
