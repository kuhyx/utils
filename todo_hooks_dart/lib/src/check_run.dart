import 'dart:async';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:todo_hooks/src/context.dart';

/// How a check ended; [code] is null when it did not start or took too long.
class CheckResult {
  const CheckResult._(this.code, this._limit, {this.late = false});

  /// The exit code.
  final int? code;

  /// Whether its time was up.
  final bool late;

  final Duration _limit;

  /// Whether the work is done.
  bool get passed => code == 0;

  /// In words.
  String get words {
    if (late) return 'timed out after ${_limit.inSeconds}s';
    return code == null ? 'could not start' : 'exit $code';
  }
}

/// Runs the shell text [check] in [folder], for [limit] at most; then all that
/// it has started ends too. [wrapper] is a script to run it in.
Future<CheckResult> runCheck(
  Context context,
  String check,
  PythonPath folder, {
  required Duration limit,
  String? wrapper,
}) async {
  final Process process;
  try {
    // setsid gives it a group of its own, so one signal reaches all of it.
    process = await Process.start(
      'setsid',
      [
        'bash', '-c', r'exec "$@" </dev/null >/dev/null 2>&1', 'check', //
        ?wrapper, 'bash', '-c', check,
      ],
      workingDirectory: folder.text,
      // In a hook git says where its files are, and the check asks git too.
      environment: {
        for (final MapEntry(:key, :value) in context.environment.entries)
          if (!key.startsWith('GIT_')) key: value,
      },
      includeParentEnvironment: false,
    );
  } on ProcessException {
    return CheckResult._(null, limit);
  }
  try {
    return CheckResult._(await process.exitCode.timeout(limit), limit);
  } on TimeoutException {
    Process.killPid(-process.pid, ProcessSignal.sigkill);
    await process.exitCode;
    return CheckResult._(null, limit, late: true);
  }
}
