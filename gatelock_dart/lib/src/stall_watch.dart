/// Says why the window stood still, and reports a stall that is the lock's own.
///
/// Drawing and the rules share one thread, so the line comes right after the
/// stall and not during it. The state of the PC is still the one of the stall:
/// the kernel's pressure figures look back ten seconds.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:gatelock/src/error_spool.dart';
import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/lock_guard.dart' show Repeat;
import 'package:gatelock/src/server_watch.dart';
import 'package:gatelock/src/uptime.dart';
import 'package:gatelock/src/x_server.dart';

/// How often the thread shows that it runs.
const Duration kStallBeat = Duration(milliseconds: 100);

/// A beat this much too late is worth a line.
const Duration kStallLimit = Duration(milliseconds: 500);

/// A stall is the X server's when it was stuck for this much of it: a server
/// that takes a request between two long waits answers some questions at once,
/// and those count nothing.
const double kServerShare = 0.8;

/// The folder of the service that [proc] (`/proc/<pid>`) says a process runs
/// in; null for a shared group (a terminal's), which counts other programs too.
String? serviceGroup([
  String proc = '/proc/self',
  String groups = '/sys/fs/cgroup',
]) {
  try {
    final name = File('$proc/cgroup').readAsStringSync().trim();
    if (name.endsWith('.service')) return '$groups${name.split(':').last}';
  } on FileSystemException {
    // Then nothing is taken off a stall.
  }
  return null;
}

/// How long the PC held some services still, from the kernel's pressure totals
/// of [groups].
class PcStall {
  /// Counts from now on.
  new(this.groups) {
    _last = _read();
  }

  static final _full = RegExp(r'^full .*\btotal=(\d+)', multiLine: true);

  /// The folders of the services.
  final List<String> groups;

  late List<List<int>?> _last;

  List<List<int>?> _read() => [for (final group in groups) _totals(group)];

  static List<int>? _totals(String group) {
    try {
      return [
        for (final name in const ['cpu', 'memory', 'io'])
          int.parse(
            _full
                    .firstMatch(
                      File('$group/$name.pressure').readAsStringSync(),
                    )
                    ?.group(1) ??
                '0',
          ),
      ];
    } on FileSystemException {
      // The kernel may not count it; then nothing is taken off a stall.
      return null;
    }
  }

  /// The time stood still since the last call; zero when unknown. A page read
  /// back from swap counts as memory and as disk: the larger one is taken.
  Duration sinceLast() {
    final before = _last;
    final now = _last = _read();
    var stood = 0;
    for (final (index, totals) in now.indexed) {
      final old = before[index];
      if (old == null || totals == null) continue;
      final [cpu, memory, disk] = [
        for (final (i, total) in totals.indexed) max(total - old[i], 0),
      ];
      stood += cpu + max(memory, disk);
    }
    return Duration(microseconds: stood);
  }
}

/// What the kernel in [proc] says of the load of the PC, on one line.
String systemLoad([String proc = '/proc']) {
  final said = <String>[];
  for (final name in const [
    'pressure/cpu',
    'pressure/io',
    'pressure/memory',
    'loadavg',
  ]) {
    try {
      final text = File('$proc/$name').readAsStringSync().trim();
      said.add('$name: ${text.replaceAll('\n', ' | ')}');
    } on FileSystemException catch (error) {
      said.add('$name: unknown (${error.message})');
    }
  }
  return said.join('; ');
}

/// The virtual terminal on the monitor (`tty7`); empty where there is none.
String activeVt([String path = '/sys/class/tty/tty0/active']) {
  try {
    return File(path).readAsStringSync().trim();
  } on FileSystemException {
    return '';
  }
}

/// Watches the thread it runs on until [stop].
///
/// Three stalls are not the lock's own, and are only logged or counted in the
/// board's one ticket of a PC that is too full: the window was not on the
/// monitor, the PC stood still, or the X server was stuck in the kernel.
class StallWatch {
  /// Watches from now on. [start] finds the last four by itself.
  new(
    this.errors, {
    required this.pc,
    this.home = '',
    this.server,
    this.vt = activeVt,
    this.uptime = elapsedSoFar,
    this.load = systemLoad,
    Repeat repeat = Timer.periodic,
  }) {
    _last = uptime();
    _shown = vt();
    _timer = repeat(kStallBeat, (_) => unawaited(_beat()));
  }

  /// Watches a window on the X server that [environment] names.
  static Future<StallWatch> start(
    ErrorReporter errors, {
    Map<String, String>? environment,
  }) async {
    final env = environment ?? Platform.environment;
    final path = socketOf(env['DISPLAY'] ?? '');
    final pid = await serverPid(path);
    return StallWatch(
      errors,
      pc: PcStall([
        ?serviceGroup(),
        if (pid != null) ?serviceGroup('/proc/$pid'),
      ]),
      home: terminalOf(pid),
      server: path == null || pid == null
          ? null
          : await ServerWatcher.start(path, pid, errors.threshold ~/ 4),
    );
  }

  /// Gets each stall over its threshold.
  final ErrorReporter errors;

  /// How long the PC stood still.
  final PcStall pc;

  /// The terminal the X server draws on; empty (Xvfb) counts as the one that
  /// was shown before.
  final String home;

  /// How long the X server was stuck; null when it is not known.
  final ServerWatcher? server;

  /// The terminal on the monitor.
  final String Function() vt;

  /// A clock that only goes forward.
  final Duration Function() uptime;

  /// The load of the PC, for the log.
  final String Function() load;

  late final Timer _timer;
  late Duration _last;
  late String _shown;

  GateLog get _warn => errors.warn;

  Future<void> _beat() async {
    final now = uptime();
    final late = now - _last - kStallBeat;
    _last = now;
    final before = _shown;
    final shown = _shown = vt();
    final byPc = pc.sinceLast();
    if (late < kStallLimit) return server?.beat();
    final (ms, pcMs) = (late.inMilliseconds, byPc.inMilliseconds);
    _warn(
      'the lock stood still for $ms ms, $pcMs ms of it the PC did: ${load()}',
    );
    final held = await server?.stuckSince() ?? Duration.zero;
    if (late <= errors.threshold) return;
    final own = home.isEmpty ? before : home;
    if (before.isNotEmpty && shown.isNotEmpty) {
      if (before != own || shown != own) {
        return _warn(
          'the window was off the monitor ($before before, $shown after, the '
          'window on $own): nobody waited, not reported',
        );
      }
    }
    final longer = held > byPc ? held : byPc;
    if (late - longer <= errors.threshold || held >= late * kServerShare) {
      final blame = held > byPc
          ? '${held.inMilliseconds} ms of it the X server was stuck and '
                'answered nobody'
          : '$pcMs ms of it the PC stood still';
      final logLine = 'the lock stood still for $ms ms, $blame';
      _warn(logLine);
      return errors.report(overloadKind, logLine);
    }
    errors.slow(
      'lock.frame',
      ms,
      waitId: '$pid-${now.inMilliseconds}',
      cause: {'pcStalledMs': pcMs},
    );
  }

  /// Ends the watch.
  void stop() {
    _timer.cancel();
    server?.stop();
  }
}
