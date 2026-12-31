/// Says who keeps the input from the lock, and asks a weaker lock to end.
library;

import 'dart:io';

import 'package:gatelock/src/arbiter.dart';
import 'package:gatelock/src/claims.dart';
import 'package:gatelock/src/grab_policy.dart';

/// Sends a signal to a process; false when that failed.
typedef SendSignal = bool Function(int pid, ProcessSignal signal);

/// Names the holder of a grab that this app cannot get.
///
/// A holder of a higher rank is left alone: asking again is the right thing
/// then. X does not say who has a grab, so a password prompt is only named as
/// being there.
class GrabBlocked {
  /// Reads the holder from [arbiter]; [policy] says if a weaker one is ended.
  new(this.arbiter, this.policy, {this.kill = Process.killPid});

  /// This app's arbiter.
  final Arbiter arbiter;

  /// Whether a weaker holder is asked to end.
  final GrabPolicy policy;

  /// Sends the signal.
  final SendSignal kill;

  final Set<int> _asked = {};

  /// Another lock app that has the screen; never this one.
  Claim? get _otherHolder {
    final holder = arbiter.describeHolder();
    return holder?.instanceId == arbiter.claim.instanceId ? null : holder;
  }

  /// One line in the log after [attempts] tries, with [prompts] on the screen.
  void report(int attempts, List<String> prompts) {
    final holder = _otherHolder;
    if (holder == null) {
      final seen = prompts.isEmpty
          ? ''
          : '; system prompt on screen: ${prompts.join(', ')}';
      return arbiter.warn(
        'global grab still blocked after $attempts attempts; no other gatelock '
        'app holds it -- a non-gatelock X client does (e.g. a fullscreen game '
        'or a credential prompt)$seen',
      );
    }
    final Claim(:app, :rank, :pid, :started) = holder;
    arbiter.warn(
      'global grab still blocked after $attempts attempts; held by gatelock '
      'app $app (rank $rank, pid $pid) since $started',
    );
    _preempt(holder);
  }

  /// Once per process. SIGTERM, so that it gives everything back by itself.
  void _preempt(Claim holder) {
    final own = arbiter.claim.rank;
    if (!policy.preemptWeakerHolder || holder.rank >= own) return;
    if (!_asked.add(holder.pid)) return;
    arbiter.warn(
      'preempting weaker holder ${holder.app} (rank ${holder.rank}, '
      'pid ${holder.pid}) so rank $own can arm',
    );
    if (!kill(holder.pid, ProcessSignal.sigterm)) {
      arbiter.warn('could not signal holder pid ${holder.pid}');
    }
  }
}
