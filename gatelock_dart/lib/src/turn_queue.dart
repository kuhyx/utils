/// Waits for a turn at the screen, with no window.
///
/// Two rules: never end because another lock runs (starting that one would be
/// a way out of this one), and never leave the machine unlocked: past the
/// deadline it locks anyway and says so.
library;

import 'package:gatelock/src/agent_proof.dart';
import 'package:gatelock/src/arbiter.dart';
import 'package:gatelock/src/claims.dart';

/// Between two looks at the claims.
const Duration kQueuePoll = Duration(seconds: 2);

/// Before the first look, so that lockers that start together see each other.
const Duration kStartupGrace = Duration(milliseconds: 1500);

/// The longest wait.
const Duration kQueueDeadline = Duration(hours: 6);

/// How often a wait that goes on is reported again.
const Duration kQueueHeartbeat = Duration(minutes: 5);

/// How a wait ended.
class QueueResult {
  /// Makes a result.
  const new({
    required this.waited,
    required this.blockedBy,
    required this.timedOut,
  });

  /// How long it was.
  final Duration waited;

  /// The apps that were first, in the order they were seen.
  final List<String> blockedBy;

  /// Whether the deadline ended it.
  final bool timedOut;

  /// Whether there was anything to wait for.
  bool get queued => blockedBy.isNotEmpty;
}

/// The live claims with a higher rank than [arbiter].
///
/// Only the rank counts: the higher app has the screen now, however firmly it
/// locks. An agent release counts only while [honoured] says it is real.
List<Claim> strongerClaims(Arbiter arbiter, {ProcTable? procs}) => [
  for (final claim in honoured(
    arbiter.live(),
    procs: procs,
    warn: arbiter.warn,
  ))
    if (claim.instanceId != arbiter.claim.instanceId &&
        claim.rank > arbiter.claim.rank)
      claim,
];

/// Waits until no higher locker has the screen.
///
/// The [arbiter] must be published, so that lower ones wait for it in turn.
/// [onState] gets the apps ahead: when that list grows, at each heartbeat, and
/// an empty one at the end.
Future<QueueResult> waitForTurn(
  Arbiter arbiter, {
  Duration poll = kQueuePoll,
  Duration grace = kStartupGrace,
  Duration deadline = kQueueDeadline,
  void Function(List<String> blockedBy, Duration waited)? onState,
  Future<void> Function(Duration)? sleep,
  Duration Function()? elapsed,
  ProcTable? procs,
}) async {
  final watch = Stopwatch()..start();
  final waited = elapsed ?? () => watch.elapsed;
  final nap = sleep ?? Future<void>.delayed;
  final (name, warn) = (arbiter.claim.app, arbiter.warn);
  final seen = <String>[];
  var nextBeat = kQueueHeartbeat;
  void tell(List<String> apps, Duration at) =>
      onState?.call(List.unmodifiable(apps), at);

  if (grace > Duration.zero) await nap(grace);
  while (true) {
    final ahead = strongerClaims(arbiter, procs: procs);
    final now = waited();
    if (ahead.isEmpty) {
      if (seen.isNotEmpty) {
        warn('$name waited ${now.inSeconds}s behind ${seen.join(', ')}');
      }
      tell(const [], now);
      return QueueResult(waited: now, blockedBy: seen, timedOut: false);
    }
    var grew = false;
    for (final claim in ahead) {
      if (seen.contains(claim.app)) continue;
      seen.add(claim.app);
      grew = true;
      warn('$name waits for ${claim.app} (rank ${claim.rank}), no window');
    }
    if (grew) tell(seen, now);
    if (now >= nextBeat) {
      warn(
        '$name has been queued behind ${seen.join(', ')} for '
        '${now.inSeconds}s with no window -- still waiting '
        '(deadline ${deadline.inSeconds}s)',
      );
      tell(seen, now);
      while (nextBeat <= now) {
        nextBeat += kQueueHeartbeat;
      }
    }
    if (now >= deadline) {
      warn(
        '$name waited ${now.inSeconds}s behind ${seen.join(', ')} and gave '
        'up waiting -- arming anyway rather than leaving the machine unlocked',
      );
      tell(const [], now);
      return QueueResult(waited: now, blockedBy: seen, timedOut: true);
    }
    await nap(poll);
  }
}
