import 'dart:io';

import 'package:gate_stamp/src/shell.dart';
import 'package:gate_stamp/src/store.dart';

const int _keepSteps = 500;
const int _keepLogsDays = 7;
const int _tail = 20;

/// The ids with no record of a pass on [tree].
List<String> missingSteps(String tree, List<String> ids) {
  final passed = recordLines(recordPath('gate-steps')).toSet();
  return [
    for (final id in ids)
      if (!passed.contains('$tree $id')) id,
  ];
}

/// Notes that [hook] passed on [tree]. The records of other trees stay:
/// worktrees share the file, and two gates must not wipe each other's passes.
/// The caller holds the lock.
void recordStep(String tree, String hook) {
  final path = recordPath('gate-steps');
  final lines = recordLines(path);
  final kept = lines.skip(
    lines.length > _keepSteps ? lines.length - _keepSteps : 0,
  );
  final line = '$tree $hook';
  replaceRecord(path, [...kept, if (!kept.contains(line)) line]);
}

/// Whether the build queue ended a step before its turn came (exit 75). A
/// script around the build may turn the 75 into a 1: then the line of the
/// queue is the last one. A step that ran and failed, or that the time cap
/// killed, was not put off.
bool wasPutOff(List<String> log) {
  if (log.any((line) => line.startsWith('TIME CAP:'))) return false;
  if (log.contains('- exit code: 75')) return true;
  final last = log.where((line) => line.trim().isNotEmpty).lastOrNull;
  return last?.startsWith('buildlock: queued') ?? false;
}

/// How one step ended.
typedef StepEnd = ({int code, int seconds});

/// Runs steps side by side, each in a process of its own with a log.
class StepRunner {
  /// Logs go to a folder of [tree], so another worktree has its own.
  StepRunner(String tree)
    : _logs = '${recordPath('gate-logs')}/${short(tree)}' {
    final all = Directory(_logs).parent..createSync(recursive: true);
    final now = DateTime.now();
    for (final old in all.listSync(followLinks: false)) {
      final age = now.difference(old.statSync().modified);
      if (age.inDays > _keepLogsDays) old.deleteSync(recursive: true);
    }
    // After the old ones go: the folder of this tree may be one of them.
    Directory(_logs).createSync();
  }

  final String _logs;
  final Map<String, StepEnd> _ends = {};

  /// Runs [todo]: [first] alone, as the rest may share what it builds, then
  /// the rest, [jobs] at a time (0: all at once). True when all passed.
  Future<bool> run(List<String> todo, String first, int jobs) async {
    final watch = Stopwatch()..start();
    var rest = todo.where((id) => id != first).toList();
    if (todo.first == first) {
      stdout.writeln(
        'gate-stamp: $first (alone: the rest may share what it builds)',
      );
      if (await _runLogged(first) != 0) rest = [];
    }
    if (rest.isNotEmpty) {
      final most = jobs > 0 ? jobs : rest.length;
      stdout.writeln('gate-stamp: ${rest.length} step(s), $most at a time');
      final queue = rest.iterator;
      Future<void> worker() async {
        while (queue.moveNext()) {
          await _runLogged(queue.current);
        }
      }

      await Future.wait([for (var n = 0; n < most; n++) worker()]);
    }
    return _report(todo, watch.elapsed.inSeconds);
  }

  String _logOf(String id) => '$_logs/$id.log';

  /// A step that the build queue put off starts again, for `GATE_QUEUE_SEC`
  /// seconds at most: the queue keeps its place for the same command.
  Future<int> _runLogged(String id) async {
    final most =
        int.tryParse(Platform.environment['GATE_QUEUE_SEC'] ?? '') ?? 1800;
    final watch = Stopwatch()..start();
    var told = false;
    int code;
    while (true) {
      code = await runApart('sh', [
        '-c', r'exec "$@" >"$0" 2>&1', _logOf(id), //
        Platform.resolvedExecutable, 'step', id,
      ]);
      if (code == 0 || watch.elapsed.inSeconds >= most) break;
      if (!wasPutOff(recordLines(_logOf(id)))) break;
      if (!told) stdout.writeln('gate-stamp: $id waits for the build queue');
      told = true;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    final end = (code: code, seconds: watch.elapsed.inSeconds);
    File('$_logs/$id.rc').writeAsStringSync('${end.code} ${end.seconds}\n');
    _ends[id] = end;
    return code;
  }

  /// How each step ended, and the end of the log of each that failed.
  bool _report(List<String> todo, int seconds) {
    for (final id in todo) {
      final (word, time, note) = switch (_ends[id]) {
        null => ('SKIP', '-', ' (the first step failed)'),
        (code: 0, :final seconds) => ('ok', '${seconds}s', ''),
        (code: _, :final seconds) => ('FAIL', '${seconds}s', ''),
      };
      stdout.writeln('  ${word.padRight(6)} ${time.padLeft(5)}  $id$note');
    }
    var failed = _ends.length < todo.length;
    for (final id in todo) {
      final code = _ends[id]?.code ?? 0;
      if (code == 0) continue;
      failed = true;
      stdout.writeln('---- $id (exit $code): last lines of ${_logOf(id)}');
      final log = recordLines(_logOf(id));
      log
          .skip(log.length > _tail ? log.length - _tail : 0)
          .forEach(stdout.writeln);
    }
    stdout.writeln(
      failed
          ? 'gate-stamp: steps FAILED after ${seconds}s; tree not stamped'
          : 'gate-stamp: every step passed in ${seconds}s',
    );
    return !failed;
  }
}
