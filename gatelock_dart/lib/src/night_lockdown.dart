/// Whether tonight's evening lockdown has already happened.
///
/// Opt-in: a gate that earns nothing (diet-guard) never asks. No stamp and an
/// unusable one both mean no lockdown, so the gate locks as before.
library;

import 'dart:io';

import 'package:gatelock/src/gate_log.dart';

/// Where night-lockdown-enter.sh writes the epoch of its latest lock.
const String kNightLockdownStamp = '/var/lib/night-lockdown/locked_at_epoch';

/// A lock of the same day from this local hour on is the evening lockdown.
const int kEveningFromHour = 12;

final _epoch = RegExp(r'^[+-]?[0-9]+(?:_[0-9]+)*$');

/// When today's evening lockdown locked, in local time, or null.
DateTime? eveningLockdownToday({
  File? stamp,
  DateTime? now,
  GateLog warn = warnOnStderr,
}) {
  final file = stamp ?? File(kNightLockdownStamp);
  final here = (now ?? DateTime.now()).toLocal();
  final locked = _read(file, warn);
  if (locked == null ||
      (locked.year, locked.month, locked.day) !=
          (here.year, here.month, here.day) ||
      locked.hour < kEveningFromHour) {
    return null;
  }
  if (locked.isAfter(here)) {
    warn('Night-lockdown stamp ${file.path} is in the future ($locked)');
    return null;
  }
  return locked;
}

DateTime? _read(File file, GateLog warn) {
  final String text;
  try {
    text = String.fromCharCodes(file.readAsBytesSync()).trim();
  } on PathNotFoundException {
    return null;
  } on FileSystemException catch (error) {
    final why = error.osError?.message ?? error.message;
    warn('Cannot read night-lockdown stamp ${file.path} ($why)');
    return null;
  }
  final seconds = _epoch.hasMatch(text)
      ? int.tryParse(text.replaceAll('_', ''))
      : null;
  // Past year 9999 Python has no date.
  if (seconds == null || seconds.abs() > 253402300799) {
    warn('Night-lockdown stamp ${file.path} is not a unix epoch');
    return null;
  }
  return DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
}
