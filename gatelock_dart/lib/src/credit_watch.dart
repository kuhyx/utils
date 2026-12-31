/// An open lock notices that the day was satisfied while it was up.
///
/// Each look is one `stat` per file. The owner is asked only when a file
/// changed, and at the first look. It fails closed: only a clear yes lifts the
/// lock, and whatever goes wrong is asked again at the next look.
library;

import 'dart:async';

import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/lock_guard.dart' show Repeat;
import 'package:gatelock/src/posix.dart';

/// Between two looks at the files.
const Duration kCreditPoll = Duration(seconds: 3);

/// Calls [onCredit] once when [isDone] says yes; it must close the window in
/// the usual way. A file in [paths] that is not there yet is normal.
///
/// The watch ends when the timer it gives is cancelled, or after [onCredit]
/// has worked.
Timer watchCredit(
  List<String> paths, {
  required FutureOr<bool> Function() isDone,
  required FutureOr<void> Function() onCredit,
  Duration poll = kCreditPoll,
  Repeat repeat = Timer.periodic,
  GateLog warn = warnOnStderr,
}) {
  if (paths.isEmpty) {
    throw ArgumentError.value(paths, 'paths', 'needs a file to watch');
  }
  if (poll <= Duration.zero) {
    throw ArgumentError.value(poll, 'poll', 'must be positive');
  }
  String? seen;
  var busy = false;

  String? look() {
    final parts = <String>[];
    for (final path in paths) {
      final stamp = fileStamp(path);
      if (stamp == null) {
        warn(
          'could not stat $path while the lock is up -- keeping the lock and '
          'trying again in ${poll.inSeconds} s',
        );
        return null;
      }
      parts.add(stamp);
    }
    return parts.join('|');
  }

  return repeat(poll, (timer) async {
    if (busy) return;
    busy = true;
    try {
      final now = look();
      if (now == null || now == seen) return;
      seen = now;
      if (!await isDone()) return;
      // It may have been cancelled while the owner was thinking.
      if (!timer.isActive) return;
      await onCredit();
      timer.cancel();
    } on Object catch (error, trace) {
      warn(
        'credit check failed while the lock is up -- keeping the lock and '
        'trying again in ${poll.inSeconds} s: $error\n$trace',
      );
      seen = null;
    } finally {
      busy = false;
    }
  });
}
