/// Makes the lock that holds the input step back for a Claude agent's test.
///
/// It publishes a claim above every locker that names the lock. The lock hides
/// and lets go of the input but keeps its own claim; new locks wait behind the
/// release. The debt is untouched, and the lock comes back within a second of
/// the end of this process. Each lock checks the release itself, by
/// `honoured`, so the check here only saves a useless try.
library;

import 'dart:async';
import 'dart:io';

import 'package:gatelock/src/agent_proof.dart';
import 'package:gatelock/src/arbiter.dart';
import 'package:gatelock/src/claims.dart';
import 'package:gatelock/src/posix.dart';
import 'package:python_compat/python_compat.dart';

/// Not the run of an agent, or one that began before the lock.
const int kExitRefused = 2;

/// No lock is up.
const int kExitFree = 3;

/// A lock is up but does not hold the input.
const int kExitPending = 4;

/// The lock did not step back.
const int kExitStuck = 5;

/// How long a lock may take to step back.
const Duration kStepBack = Duration(seconds: 15);

/// The shortest reason, in characters.
const int kMinReason = 10;

/// Where a release looks and reports; a test replaces each part.
class ReleaseEnv {
  /// The real machine, unless told otherwise.
  new({
    Directory? claims,
    File? log,
    ProcTable? procs,
    this.journal = writeJournal,
    this.notify = showNotification,
    this.clock = DateTime.now,
    this.sleep = Future<void>.delayed,
    this.waitForOwner = waitForProcess,
  }) : claims =
           claims ?? Directory('${defaultRuntimeDir().path}/$kClaimsFolder'),
       log = log ?? _defaultLog(),
       procs = procs ?? ProcTable();

  /// The folder of the claims.
  final Directory claims;

  /// One JSON line for each start, end and refusal; cs2-coach shows it.
  final File log;

  /// The processes.
  final ProcTable procs;

  /// Writes to the system's log.
  final void Function(String text) journal;

  /// Shows a notification.
  final void Function(String title, String body) notify;

  /// The time.
  final DateTime Function() clock;

  /// Waits.
  final Future<void> Function(Duration) sleep;

  /// Waits for the end of a process, at most for a time; says what came.
  final Future<String> Function(int pid, Duration atMost, Future<void> stop)
  waitForOwner;

  static File _defaultLog() {
    final env = Platform.environment;
    final data = env['XDG_DATA_HOME'] ?? '${env['HOME'] ?? ''}/.local/share';
    return File('$data/gatelock/agent_releases.jsonl');
  }

  /// Reports one event in both logs.
  void audit(
    String event,
    String text, [
    Map<String, Object?> more = const {},
  ]) {
    journal('$event: $text');
    final row = {
      'event': event,
      'at': utcIsoText(DateTime.now()),
      'text': text,
      ...more,
    };
    try {
      log.parent.createSync(recursive: true);
      log.writeAsStringSync(
        '${pythonJsonEncode(row)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } on FileSystemException catch (error) {
      journal('could not append to ${log.path}: ${error.osError?.message}');
    }
  }
}

/// Writes [text] to the journal as a warning.
void writeJournal(String text) => _start('logger', [
  '-t', 'gatelock-agent-release', '-p', 'user.warning', '--', text, //
]);

/// Shows a notification that stays.
void showNotification(String title, String body) => _start('notify-send', [
  '-a', 'gatelock', '-u', 'critical', '--', title, body, //
]);

/// A missing program must not end a release halfway.
void _start(String program, List<String> args) {
  try {
    unawaited(
      Process.start(program, args, mode: ProcessStartMode.detached).then(
        (_) {},
        onError: (Object error) => stderr.writeln('$program failed: $error'),
      ),
    );
  } on ProcessException catch (error) {
    stderr.writeln('$program failed: $error');
  }
}

const _wasStopped = 'it was stopped';

/// Waits until the process [pid] ends, [atMost] has passed or [stop] ends.
///
/// It leaves no timer behind: one would keep this process alive after a stop.
Future<String> waitForProcess(
  int pid,
  Duration atMost,
  Future<void> stop,
) async {
  var stopped = false;
  unawaited(stop.then((_) => stopped = true));
  const ended = 'its test process exited';
  final watch = ProcessWatch.open(pid);
  if (watch == null) return ended;
  final time = Stopwatch()..start();
  try {
    while (!watch.hasEnded) {
      if (stopped) return _wasStopped;
      if (time.elapsed >= atMost) return 'the ${_minutes(atMost)} min cap';
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return ended;
  } finally {
    watch.close();
  }
}

String _minutes(Duration time) => (time.inSeconds / 60).toStringAsFixed(0);

/// The lock that holds the input now, or null.
Claim? grabHolder(List<Claim> claims) => claims
    .where((c) => c.app != kAgentApp && c.grabHeld && c.grab != 'none')
    .firstOrNull;

/// Takes the release, keeps it until the test ends and gives it back.
///
/// The end of [stop] ends it early. [say] gets the one line for the caller.
Future<int> releaseForAgent(
  String reason,
  Duration atMost,
  ReleaseEnv env, {
  required void Function(String line) say,
  Future<void>? stop,
}) async {
  final claims = liveClaims(env.claims);
  final lock = grabHolder(claims);
  if (lock == null) {
    final up = [
      for (final claim in claims)
        if (claim.app != kAgentApp && claim.grab != 'none') claim.app,
    ];
    say(
      up.isEmpty
          ? 'free: no lock is up'
          : 'pending: ${up.join(', ')} up but no grab held',
    );
    return up.isEmpty ? kExitFree : kExitPending;
  }
  final owner = parentPid();
  final why = releaseRefusal(pid, lock, env.procs, secondsOf(env.clock()));
  if (why != null) {
    env.audit('refused', '$reason: $why', {'lock': lock.app, 'pid': pid});
    say('refused: $why');
    return kExitRefused;
  }
  final cap = atMost < kMaxRelease ? atMost : kMaxRelease;
  final file = _publish(env, lock);
  final since = env.clock();
  env
    ..audit('start', '${lock.app} steps back for a Claude test: $reason', {
      'lock': lock.app,
      'reason': reason,
      'pid': pid,
      'owner': owner,
      'cap_s': cap.inSeconds,
    })
    ..notify('🔓 ${lock.app}', 'Claude: $reason (≤ ${_minutes(cap)} min)');
  var ended = _wasStopped;
  var stopped = false;
  final stopping = stop ?? Completer<void>().future;
  unawaited(stopping.then((_) => stopped = true));
  try {
    final free = await _hasSteppedBack(env, lock, () => stopped);
    if (stopped) return 0;
    if (!free) {
      say('stuck: ${lock.app} still holds the grab');
      ended = 'the lock did not step back';
      return kExitStuck;
    }
    say(
      'released: ${lock.app} (rank ${lock.rank}) '
      'for at most ${_minutes(cap)} min',
    );
    ended = await env.waitForOwner(owner, cap, stopping);
    return 0;
  } finally {
    try {
      File(file.path).deleteSync();
    } on FileSystemException {
      // The end of the lock on it is enough.
    }
    file.close();
    final took = env.clock().difference(since).inMilliseconds / 1000;
    env
      ..audit(
        'end',
        "${lock.app}'s lock is back after ${took.round()} s ($ended)",
        {'lock': lock.app, 'seconds': took.round()},
      )
      ..notify('🔒 ${lock.app}', '${(took / 60).toStringAsFixed(1)} min');
  }
}

LockableFile _publish(ReleaseEnv env, Claim lock) {
  final claim = Claim(
    app: kAgentApp,
    rank: kAgentRank,
    pid: pid,
    started: utcIsoText(DateTime.now()),
    grab: 'global',
    disableVt: true,
    instanceId: newInstanceId(),
    released: lock.instanceId,
  );
  env.claims.createSync(recursive: true);
  final path = '${env.claims.path}/$kAgentRank-$pid-${claim.instanceId}.json';
  final file = LockableFile.open(path, create: true);
  if (file == null) throw FileSystemException('Cannot open', path);
  if (!file.tryLock() || !file.replace(claim.toJson())) {
    file.close();
    throw FileSystemException('Cannot publish', path);
  }
  return file;
}

Future<bool> _hasSteppedBack(
  ReleaseEnv env,
  Claim lock,
  bool Function() stopped,
) async {
  final deadline = env.clock().add(kStepBack);
  while (!stopped() && env.clock().isBefore(deadline)) {
    final now = liveClaims(env.claims)
        .where((claim) => claim.instanceId == lock.instanceId)
        .firstOrNull;
    if (now == null || !now.grabHeld) return true;
    await env.sleep(const Duration(milliseconds: 200));
  }
  return false;
}

const _usage =
    'usage: gatelock-agent-release --reason REASON [--minutes MINUTES]';

/// The command: reads [args] and gives the exit code.
Future<int> agentReleaseMain(
  List<String> args, {
  required void Function(String line) say,
  required void Function(String line) complain,
  ReleaseEnv? env,
  Future<void>? stop,
}) async {
  final given = <String, String>{};
  String? wrong;
  for (var i = 0; i < args.length && wrong == null; i++) {
    if (args[i] case '-h' || '--help') {
      say(_usage);
      return 0;
    }
    final cut = args[i].indexOf('=');
    final name = cut < 0 ? args[i] : args[i].substring(0, cut);
    if (name != '--reason' && name != '--minutes') {
      wrong = 'unrecognized argument: ${args[i]}';
    } else if (cut >= 0) {
      given[name] = args[i].substring(cut + 1);
    } else if (++i < args.length) {
      given[name] = args[i];
    } else {
      wrong = 'argument $name: expected one argument';
    }
  }
  final reason = pythonStrip(given['--reason'] ?? '');
  final minutes = pythonFloatOf(
    given['--minutes'] ?? '${kMaxRelease.inMinutes}',
  );
  if (wrong == null && reason.runes.length < kMinReason) {
    wrong = '--reason needs $kMinReason+ characters';
  }
  if (wrong == null && !(minutes != null && minutes > 0)) {
    wrong = '--minutes needs a number above 0';
  }
  if (wrong != null) {
    complain('$_usage\nerror: $wrong');
    return kExitRefused;
  }
  final most = kMaxRelease.inMinutes.toDouble();
  final seconds = (minutes! < most ? minutes : most) * 60;
  return await releaseForAgent(
    reason,
    Duration(milliseconds: (seconds * 1000).round()),
    env ?? ReleaseEnv(),
    say: say,
    stop: stop,
  );
}
