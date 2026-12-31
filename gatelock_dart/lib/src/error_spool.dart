/// Error and slow-wait reports for the app-errors spool.
///
/// Each report is one JSON line in `$XDG_STATE_HOME/app-errors-spool`, which
/// the `app-errors` timer of the PC reads (`DOCS-app-errors.md`). The Python
/// apps write the same lines.
library;

import 'dart:async';
import 'dart:io';

import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/posix.dart';
import 'package:python_compat/python_compat.dart';

/// The kind the board files as "bring this wait under 1 s".
const slowKind = 'perf.slow';

/// The kind the board counts in its one ticket of a PC that is too full.
const overloadKind = 'pc.overload';

/// The folder where reports wait until the PC reads them.
String defaultSpool([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  var base = env['XDG_STATE_HOME'] ?? '';
  if (base.isEmpty) base = '${env['HOME']}/.local/state';
  return '$base/app-errors-spool';
}

/// Writes the reports of one app, and never throws into the code it watches.
///
/// The same error counts once per [window], and each minute has a cap.
class ErrorReporter {
  /// A reporter for [app]; tests give their own [spool] and clocks.
  new({
    required this.app,
    required this.repo,
    String mark = '',
    String? spool,
    this.build = 0,
    this.version,
    this.threshold = const Duration(seconds: 1),
    this.stillAfter = const Duration(seconds: 5),
    this.clock = DateTime.now,
    Duration Function()? monotonic,
    this.warn = warnOnStderr,
  }) : mark = mark.isEmpty ? '${app.replaceAll('-', '_')}/' : mark,
       spool = spool ?? defaultSpool(),
       monotonic = monotonic ?? _sinceStart;

  static final _running = Stopwatch()..start();

  static Duration _sinceStart() => _running.elapsed;

  /// How long the same error is left out.
  static const window = Duration(seconds: 30);

  /// Most errors written in one minute.
  static const maxPerMinute = 20;

  /// Most slow waits written in one minute.
  static const maxSlowPerMinute = 30;

  /// The app's name, which is also the file's.
  final String app;

  /// The app's repository.
  final String repo;

  /// The source folder that marks the app's own stack frames.
  final String mark;

  /// The folder of the report file.
  final String spool;

  /// The build number in every report.
  final int build;

  /// The version in every report, left out when empty.
  final String? version;

  /// A wait up to this long is not reported.
  final Duration threshold;

  /// When a wait that has not ended yet is reported.
  final Duration stillAfter;

  /// The wall time, for the reports and the limits.
  final DateTime Function() clock;

  /// The time for waits. Never the wall clock: a clock step is not a wait.
  final Duration Function() monotonic;

  /// Takes the reason when a report could not be written.
  final GateLog warn;

  final Map<String, DateTime> _seen = {};
  final Map<String, (DateTime, int)> _minutes = {};
  bool _busy = false;
  int _serial = 0;

  bool _allowed(String bucket, int cap) {
    final now = clock();
    var (start, count) = _minutes[bucket] ?? (now, 0);
    if (now.difference(start) >= const Duration(minutes: 1)) {
      (start, count) = (now, 0);
    }
    if (count >= cap) return false;
    _minutes[bucket] = (start, count + 1);
    return true;
  }

  void _put(Map<String, Object?> entry) {
    final at = clock().toUtc().toIso8601String();
    final line = pythonJsonEncode({
      ...entry,
      // Milliseconds, cut off: what is left of the microseconds goes.
      'at': '${at.substring(0, 23)}Z',
      'repo': repo,
      'mark': mark,
      'build': build,
      if (version case final version? when version.isNotEmpty)
        'version': version,
    }, sortKeys: true);
    Directory(spool).createSync(recursive: true);
    final path = '$spool/$app.jsonl';
    if (!appendTo(path, '$line\n')) {
      throw FileSystemException('cannot write', path);
    }
  }

  /// [path] from the package that holds it: no home folder in a report.
  String shortPath(String path) {
    for (final anchor in const ['site-packages/', 'dist-packages/']) {
      if (path.contains(anchor)) return path.split(anchor).last;
    }
    if (path.contains(mark)) return '$mark${path.split(mark).last}';
    final parts = path.split('/').where((part) => part.isNotEmpty);
    return parts.isEmpty ? '' : parts.last;
  }

  static final _frame = RegExp(r'^#\d+\s+(.+) \((.+?):(\d+)(?::\d+)?\)$');

  /// The frames of [stack] as a report shows them, innermost first.
  List<String> frames(StackTrace stack) => [
    for (final line in '$stack'.split('\n'))
      if (_frame.firstMatch(line) case final match?)
        '${shortPath(match[2]!)}:${match[3]} in ${match[1]}',
  ];

  /// `Type: message`, or the message alone when [error] is a text.
  static String _describe(Object error) {
    if (error is String) return error;
    final type = '${error.runtimeType}'.replaceFirst(RegExp('^_'), '');
    final text = '$error';
    return text.startsWith('$type: ') ? text : '$type: $text';
  }

  /// Records [error] (a thrown object or a message) as [kind].
  void report(String kind, Object error, [StackTrace? stack]) {
    if (_busy) return;
    _busy = true;
    try {
      final text = _describe(error);
      final now = clock();
      final key = '$kind|$text';
      _seen.removeWhere((_, time) => now.difference(time) >= window);
      if (_seen.containsKey(key) || !_allowed('error', maxPerMinute)) return;
      _seen[key] = now;
      _put({
        'kind': kind,
        'error': text,
        'stack': stack == null ? <String>[] : frames(stack),
      });
    } on Object catch (failure) {
      // Never into the code it watches; the log keeps the why.
      warn('app-errors: report not written: $failure');
    } finally {
      _busy = false;
    }
  }

  /// Records one wait of [ms] milliseconds on [operation].
  ///
  /// [cause] adds what is known of it: `stack`, `pcStalledMs`.
  void slow(
    String operation,
    int ms, {
    required String waitId,
    String? route,
    bool still = false,
    Map<String, Object?> cause = const {},
  }) {
    try {
      if (!_allowed('slow', maxSlowPerMinute)) return;
      _put({
        'kind': slowKind,
        'error': '$operation waited $ms ms',
        'operation': operation,
        'durationMs': ms,
        'waitId': waitId,
        'still': still,
        if (route != null && route.isNotEmpty) 'route': route,
        ...cause,
      });
    } on Object catch (failure) {
      warn('app-errors: slow wait not written: $failure');
    }
  }

  /// Starts to time a wait on [operation] (`coach.load`); end it afterwards.
  SlowWait begin(String operation, {String? route}) {
    final stamp = clock().millisecondsSinceEpoch.toRadixString(16);
    return SlowWait._(this, operation, route, '$stamp-${++_serial}');
  }

  /// Times [work] as a wait on [operation].
  Future<T> wait<T>(
    String operation,
    FutureOr<T> Function() work, {
    String? route,
  }) async {
    final handle = begin(operation, route: route);
    try {
      return await work();
    } finally {
      handle.end();
    }
  }
}

/// One timed wait, reported when it was too long or has not ended yet.
class SlowWait {
  new _(this._reporter, this.operation, this.route, this.id)
    : _started = _reporter.monotonic() {
    _timer = Timer(_reporter.stillAfter, _still);
  }

  final ErrorReporter _reporter;

  /// What is waited for.
  final String operation;

  /// Where in the app that is.
  final String? route;

  /// The same in the report of a wait that goes on and of its end.
  final String id;

  final Duration _started;
  late final Timer _timer;
  bool _ended = false;
  bool _reportedStill = false;

  int get _ms =>
      ((_reporter.monotonic() - _started).inMicroseconds / 1000).round();

  void _still() {
    _reportedStill = true;
    _reporter.slow(operation, _ms, waitId: id, route: route, still: true);
  }

  /// Ends the wait, and reports it if it was too long. Only the first counts.
  void end() {
    if (_ended) return;
    _ended = true;
    _timer.cancel();
    final ms = _ms;
    if (_reportedStill || ms > _reporter.threshold.inMilliseconds) {
      _reporter.slow(operation, ms, waitId: id, route: route);
    }
  }
}
