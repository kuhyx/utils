/// The skip that wake-alarm signed for this morning.
///
/// The rule is only: the signature is genuine, the date is today, and the time
/// is before `exempt_until`. Anything else is no skip. Nothing is written, so a
/// deleted file cannot make an unlocked day.
library;

import 'dart:io';

import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/log_integrity.dart';
import 'package:python_compat/python_compat.dart';

/// Wake-alarm's own retry takes 150 s after a start without network.
const Duration kMorningRetry = Duration(seconds: 180);

/// Between two looks at the file.
const Duration kMorningPoll = Duration(seconds: 5);

/// Where wake-alarm writes it.
File defaultMorningSessionFile() => File(
  '${Platform.environment['HOME'] ?? ''}'
  '/.local/state/wake_alarm/morning_session.json',
);

/// A skip that the morning earned.
class MorningSkip {
  /// Makes one.
  const new(this.outcome, this.exemptUntil);

  /// What the phone said about the morning.
  final String outcome;

  /// When the gate comes back.
  final DateTime exemptUntil;

  @override
  String toString() {
    final local = exemptUntil.toLocal();
    String two(int number) => '$number'.padLeft(2, '0');
    return '$outcome session, no lock until '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

/// The skip of today, or null.
///
/// With [wait], for the start of a lock only, a file that is not of today is
/// tried again for [retry] between 05:00 and 11:00: a PC that just started has
/// not got it yet.
Future<MorningSkip?> morningSkip({
  required bool wait,
  File? file,
  LogIntegrity? integrity,
  Duration retry = kMorningRetry,
  DateTime Function() clock = DateTime.now,
  Future<void> Function(Duration)? sleep,
  GateLog warn = warnOnStderr,
}) async {
  final from = file ?? defaultMorningSessionFile();
  final signer = integrity ?? LogIntegrity(warn: warn);
  final nap = sleep ?? Future<void>.delayed;
  var now = clock().toLocal();
  var entry = _today(from, signer, now, warn);
  var waited = Duration.zero;
  while (entry == null && wait && _isMorning(now) && waited < retry) {
    await nap(kMorningPoll);
    waited += kMorningPoll;
    now = clock().toLocal();
    entry = _today(from, signer, now, warn);
  }
  if (entry != null) return _skip(entry, now, warn);
  if (waited > Duration.zero) {
    warn(
      'No morning session for today after ${waited.inSeconds}s; '
      'is wake-alarm-session.timer running?',
    );
  }
  return null;
}

bool _isMorning(DateTime now) => now.hour >= 5 && now.hour < 11;

Map<String, Object?>? _today(
  File file,
  LogIntegrity signer,
  DateTime now,
  GateLog warn,
) {
  final Object? entry;
  try {
    entry = pythonJsonDecodeBytes(file.readAsBytesSync());
  } on PathNotFoundException {
    // Normal outside the morning.
    return null;
  } on FileSystemException catch (error) {
    warn('Cannot read ${file.path}: ${error.osError?.message}');
    return null;
  } on FormatException catch (error) {
    warn('Cannot read ${file.path}: ${error.message}');
    return null;
  }
  if (entry is! Map<String, Object?> || !signer.verify(entry)) {
    warn('Morning session file is not a signed object');
    return null;
  }
  return entry['date'] == '${Day(now.year, now.month, now.day)}' ? entry : null;
}

MorningSkip? _skip(Map<String, Object?> entry, DateTime now, GateLog warn) {
  final text = entry['exempt_until'];
  if (text is! String) return null;
  final until = pythonInstantOf(text);
  if (until == null) {
    warn('Morning session exempt_until unreadable: ${pythonReprOf(text)}');
    return null;
  }
  // A time without a zone is local here. The signer always writes the zone,
  // and to guess it would be a skip that nobody signed.
  if (!until.isUtc || !now.isBefore(until)) return null;
  return MorningSkip(pythonStrOf(entry['outcome']), until);
}
