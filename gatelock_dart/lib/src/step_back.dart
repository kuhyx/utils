/// The armed lock gives way to a stronger one that starts later.
///
/// Else two windows lie on top of each other and the one in front cannot be
/// clicked. The claim stays, so the lower lockers go on waiting.
library;

import 'package:gatelock/src/arbiter.dart';
import 'package:gatelock/src/claims.dart';
import 'package:gatelock/src/turn_queue.dart';
import 'package:gatelock/src/uptime.dart';

/// The pause between two looks for a stronger lock.
const Duration kStepBackPause = Duration(seconds: 1);

/// The live claims we must give way to: a higher rank that locks at least as
/// firmly. Rank alone must never weaken a lock.
List<Claim> outranking(Arbiter arbiter) => [
  for (final other in strongerClaims(arbiter))
    if (other.isAtLeastAsStrongAs(arbiter.claim)) other,
];

/// Takes the lock off the screen for a stronger one and puts it back after.
class StepBack {
  /// Nothing happens until [tick], which the window calls every
  /// [kStepBackPause].
  new(
    this.arbiter, {
    required this.armed,
    required this.hide,
    required this.rearm,
    this.uptime = elapsedSoFar,
    this.deadline = kQueueDeadline,
  });

  /// This app's arbiter.
  final Arbiter arbiter;

  /// Whether the lock is on the screen. In study mode it is not: then there is
  /// nothing to take away or to put back.
  final bool Function() armed;

  /// Hides the window and lets go of the screen.
  final Future<void> Function() hide;

  /// Shows the window, holds the screen and calls [Arbiter.setGrabHeld].
  final Future<void> Function() rearm;

  /// A clock that only goes forward.
  final Duration Function() uptime;

  /// After this long the lock comes back in any case.
  final Duration deadline;

  Duration? _since;
  bool _busy = false;

  /// Whether the lock has stepped back.
  bool get suspended => _since != null;

  /// One look. A failure is logged, and the next look tries again.
  Future<void> tick() async {
    if (_busy) return;
    _busy = true;
    try {
      if (_since case final since?) {
        await _maybeReturn(since);
      } else if (armed()) {
        await _maybeHide();
      }
    } on Object catch (error, trace) {
      arbiter.warn(
        'step-back check raised; checking continues: $error\n$trace',
      );
    } finally {
      _busy = false;
    }
  }

  Future<void> _maybeHide() async {
    final blockers = outranking(arbiter);
    if (blockers.isEmpty) return;
    final Claim(:app, :rank) = arbiter.claim;
    final names = [for (final c in blockers) '${c.app} (rank ${c.rank})'];
    arbiter.warn(
      '$app (rank $rank) steps back: ${names.join(', ')} is live and outranks '
      'it; hiding, releasing the grab, waiting with no window',
    );
    // First: whatever fails below, the next look must bring the lock back.
    _since = uptime();
    try {
      await hide();
    } finally {
      arbiter
        ..setGrabHeld(held: false)
        ..dropHolder();
    }
  }

  Future<void> _maybeReturn(Duration since) async {
    final app = arbiter.claim.app;
    final waited = uptime() - since;
    if (outranking(arbiter).isNotEmpty) {
      if (waited < deadline) return;
      arbiter.warn(
        '$app waited ${secondsText(waited)}s stepped back and gave up -- '
        're-arming anyway rather than leaving the machine unlocked',
      );
    }
    arbiter.warn(
      '$app re-arms after ${secondsText(waited)}s stepped back: nothing '
      'outranks it now',
    );
    arbiter.acquireHolder();
    await rearm();
    _since = null;
  }
}
