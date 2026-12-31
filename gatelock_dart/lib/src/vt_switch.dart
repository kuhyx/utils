/// Ctrl+Alt+F1..F12, off while the lock is on the screen.
library;

import 'dart:io';

import 'package:gatelock/src/gate_log.dart';

const _off = 'srvrkeys:none';
const _devices = '/proc/bus/input/devices';

/// What a program prints; null when it could not run or took too long.
typedef Printed = Future<String?> Function(String program, List<String> args);

/// Runs a program for ten seconds at most, under [timer].
Future<String?> printed(
  String program,
  List<String> args, {
  String timer = 'timeout',
  GateLog warn = warnOnStderr,
}) async {
  try {
    final result = await Process.run(timer, ['10', program, ...args]);
    if (result.exitCode == 0) return '${result.stdout}';
    warn('$program $args ended with ${result.exitCode}: ${result.stderr}');
  } on ProcessException catch (error) {
    warn('could not run $program: $error');
  }
  return null;
}

/// The kernel's list of input devices: another one when a keyboard is plugged
/// in, which can bring the default keymap back. Null when it cannot be read.
String? inputDevices([String path = _devices, GateLog warn = warnOnStderr]) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException catch (error) {
    warn('no list of input devices: $error');
    return null;
  }
}

/// Turns the keys off and on again, one change after the other: a late check
/// can never turn them off after they were given back.
class VtSwitch {
  /// The real programs, unless told otherwise.
  new({Printed? run, String? Function()? devices, this.warn = warnOnStderr})
    : run = run ?? ((program, args) => printed(program, args, warn: warn)),
      devices = devices ?? (() => inputDevices(_devices, warn));

  /// Where trouble is reported.
  final GateLog warn;

  /// Runs `setxkbmap`.
  final Printed run;

  /// Reads which input devices there are.
  final String? Function() devices;

  Future<void> _last = Future.value();
  String? _covered;
  bool _isOff = false;

  Future<void> _next(Future<void> Function() change) =>
      _last = _last.then((_) => change());

  Future<void> _turnOff(String? now) async {
    _isOff = true;
    if (await run('setxkbmap', ['-option', _off]) != null) _covered = now;
  }

  /// Turns the keys off.
  Future<void> off() => _next(() => _turnOff(devices()));

  /// Turns them off again when something turned them on. A new keymap stops
  /// the X server for up to two seconds, so none is loaded without need.
  Future<void> keepOff() => _next(() async {
    if (!_isOff) return;
    final now = devices();
    if (now != null && now == _covered) {
      final answer = await run('setxkbmap', ['-query']) ?? '';
      for (final line in answer.split('\n')) {
        if (line.startsWith('options:') && line.contains(_off)) return;
      }
      warn('the keymap lost $_off; turning the consoles off again');
    }
    await _turnOff(now);
  });

  /// Gives the keys back.
  Future<void> back() => _next(() async {
    if (!_isOff) return;
    _isOff = false;
    await run('setxkbmap', ['-option', '']);
  });
}
