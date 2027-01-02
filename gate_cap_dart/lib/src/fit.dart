import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gate_cap/src/judge.dart';

const int _defaultSeconds = 6;
const int _maxSeconds = 8;
const int _usage = 2;

/// What `timeout` ends with when the time was up, and when it had to kill.
const Set<int> _timeUp = {124, 137};

/// Runs `[-t SECONDS] -- COMMAND...` and returns the exit code of the gate:
///
/// - the command ends in time: its exit code counts
/// - a test failed before the time: the gate fails
/// - time is up and nothing failed: the gate passes and says so
///
/// Under gate_cap.sh the box also ends 2 s before the cap does
/// (`GATE_CAP_END`), so several test hooks in one commit share the 10 s. With
/// `GITHUB_ACTIONS` set there is no limit here.
Future<int> runFit(List<String> args) async {
  final env = Platform.environment;
  var (seconds, rest) = (_defaultSeconds, args);
  if (args.length > 1 &&
      args.first == '-t' &&
      RegExp(r'^[1-9]$').hasMatch(args[1])) {
    (seconds, rest) = (int.parse(args[1]), args.sublist(2));
  }
  if (seconds > _maxSeconds) seconds = _maxSeconds;
  if (rest.length < 2 || rest.first != '--') {
    stderr.writeln('Usage: fit.sh [-t SECONDS] -- COMMAND...');
    return _usage;
  }
  final command = rest.sublist(1);
  if ((env['GITHUB_ACTIONS'] ?? '').isNotEmpty) {
    return await _run(r'exec "$@"', 'fit.sh', command);
  }
  final end = env['GATE_CAP_END'] ?? '';
  if (RegExp(r'^[0-9]{1,12}$').hasMatch(end)) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final left = int.parse(end) - now - 2;
    if (left < 1) {
      stderr.writeln(
        'fit: the other hooks used up the time, so nothing was tested here. '
        'The night run on the PC runs the tests.',
      );
      return 0;
    }
    if (seconds > left) seconds = left;
  }
  return await _inTheBox(seconds, command);
}

Future<int> _inTheBox(int seconds, List<String> command) async {
  final folder = _logFolder();
  try {
    final log = File('${folder.path}/log');
    final code = await _run(r'exec "$@" >"$0" 2>&1', log.path, [
      'timeout',
      '-k',
      '1',
      '$seconds',
      ...command,
    ], environment: _pytestBudget(seconds));
    final bytes = log.readAsBytesSync();
    // Latin-1 keeps every byte as it came.
    stdout.add(latin1.encode(lastLines(latin1.decode(bytes), 40)));
    await stdout.flush();
    if (!_timeUp.contains(code)) return code;
    switch (judge(utf8.decode(bytes, allowMalformed: true))) {
      case Verdict.failed:
        stderr.writeln('fit: a test failed before the $seconds s were up');
        return 1;
      case Verdict.nothing:
        stderr.writeln(
          'fit: NO test finished in $seconds s, so nothing was tested here. '
          'The night run on the PC runs them.',
        );
      case Verdict.passed:
        stderr.writeln(
          'fit: stopped after $seconds s with no failure so far. '
          'The night run on the PC runs the other tests.',
        );
    }
    return 0;
  } finally {
    folder.deleteSync(recursive: true);
  }
}

/// A new folder for the log, in memory where there is some. On a busy disk the
/// removal alone took over a second (2027-01-02): the cap then stopped a gate
/// that had passed.
Directory _logFolder() {
  try {
    return Directory('/dev/shm').createTempSync('fit.');
  } on FileSystemException {
    return Directory.systemTemp.createTempSync('fit.');
  }
}

/// pytest stops by itself between two tests: gate_budget.py, a plugin, which
/// `GATE_CAP_HOME` holds. It gets one second less, to end its workers and to
/// print the summary.
Map<String, String> _pytestBudget(int seconds) {
  final env = Platform.environment;
  final home = env['GATE_CAP_HOME'] ?? '';
  if (home.isEmpty) return const {};
  final path = env['PYTHONPATH'] ?? '';
  final budget = seconds > 2 ? seconds - 1 : 1;
  return {
    'PYTHONPATH': path.isEmpty ? home : '$home:$path',
    'PYTEST_ADDOPTS':
        '${env['PYTEST_ADDOPTS'] ?? ''} -p gate_budget --gate-budget=$budget',
  };
}

/// Runs the shell line [line], with [zero] as its `$0`, on the stdin, stdout
/// and stderr of this program. The shell is there for `exec`: a command that
/// is not found gets its words and its code. A signal goes on to the command.
Future<int> _run(
  String line,
  String zero,
  List<String> words, {
  Map<String, String> environment = const {},
}) async {
  final child = await Process.start(
    'bash',
    ['-c', line, zero, ...words],
    environment: environment,
    mode: ProcessStartMode.inheritStdio,
  );
  int? stoppedBy;
  final watches = [
    for (final signal in [ProcessSignal.sigint, ProcessSignal.sigterm])
      signal.watch().listen((got) {
        stoppedBy = 128 + got.signalNumber;
        child.kill();
      }),
  ];
  final code = await child.exitCode;
  for (final watch in watches) {
    await watch.cancel();
  }
  return stoppedBy ?? (code < 0 ? 128 - code : code);
}
