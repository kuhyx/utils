/// Keeps the lock on the screen: over every monitor, with the keyboard and
/// the mouse, until it is told to let go.
library;

import 'dart:async';
import 'dart:math';

import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/grab_policy.dart';
import 'package:gatelock/src/uptime.dart';
import 'package:gatelock/src/vt_switch.dart';
import 'package:gatelock/src/x_screen.dart';

/// Between two looks at the monitors. The input is asked for at every second
/// one while another program has it; every tenth puts everything right.
const beatPause = Duration(milliseconds: 100);

/// The input must be blocked for this long before a password prompt is let in
/// front of the lock.
const promptPatience = Duration(seconds: 2);

const _usualBeatsPerGrab = 2;
const _beatsPerPass = 10;
const _passesPerVt = 30;

bool _same(List<Object?>? one, List<Object?>? other) {
  if (one == null || other == null) return one == other;
  if (one.length != other.length) return false;
  for (final (index, item) in one.indexed) {
    if (item != other[index]) return false;
  }
  return true;
}

/// Starts a timer that repeats.
typedef Repeat = Timer Function(Duration pause, void Function(Timer) body);

/// The hold of the lock on the screen. Only [suspend] and [close] weaken it.
class LockGuard {
  /// Nothing happens before [arm].
  new({
    required this.screen,
    required this.vt,
    required this.onMonitors,
    required this.onGrab,
    this.policy = const GrabPolicy(),
    this.onBlocked,
    this.warn = warnOnStderr,
    this.uptime = elapsedSoFar,
    this.repeat = Timer.periodic,
  });

  /// The X server.
  final XScreen screen;

  /// The keys that switch to a text console.
  final VtSwitch vt;

  /// Gets the monitors to draw on, each time they change. None: all are dark.
  final void Function(List<Monitor> monitors) onMonitors;

  /// Gets whether the keyboard and the mouse are held, each time it changes.
  final void Function({required bool held}) onGrab;

  /// What it takes. Without a global grab, as in a demo, it takes the focus
  /// once and nothing else, so that it can never trap anybody.
  final GrabPolicy policy;

  /// Gets the number of failed tries in a row and the password prompts that are
  /// let in front, at each [GrabPolicy.logEvery]th failed try. Left out: one
  /// line in the log.
  final void Function(int attempts, List<String> prompts)? onBlocked;

  /// Where trouble is reported.
  final GateLog warn;

  /// A clock that only goes forward.
  final Duration Function() uptime;

  /// Starts the beat.
  final Repeat repeat;

  /// Whether the lock is on the screen.
  bool get armed => _beat != null;

  /// Whether the keyboard and the mouse are held.
  bool get held => _held;

  Timer? _beat;
  bool _held = false;
  bool _closed = false;
  bool _blind = false;
  List<Monitor>? _monitors;
  List<String> _prompts = const [];
  Duration? _blockedSince;
  int _beats = 0;
  int _passes = 0;
  int _attempts = 0;
  bool _gaveUp = false;

  /// Whether the input of every program is taken.
  bool get _global => policy.kind == GrabKind.global && !_gaveUp;

  /// How often it asks. The full pass asks each second in any case.
  int get _beatsPerGrab => switch (policy.retry) {
    null => _usualBeatsPerGrab,
    final retry => max(retry.inMicroseconds ~/ beatPause.inMicroseconds, 1),
  };

  /// Puts the lock on the screen and keeps it there. Whether the input is
  /// held; if not, it goes on asking for it. A [policy] that takes nothing
  /// from other programs has all it asks for at once.
  Future<bool> arm() async {
    if (_closed) return false;
    // Started before the window shows, but not waited for: it can take
    // seconds on a busy PC, and the screen must not stay open meanwhile.
    final consoles = policy.disableVt ? vt.off() : null;
    if (_beat == null) {
      _beats = 0;
      _gaveUp = false;
      _beat = repeat(beatPause, (_) => _onBeat());
    }
    _guarded(_pass);
    if (!_global) _guarded(screen.focus);
    await consoles;
    return _held || !_global;
  }

  /// Takes the lock off the screen. The text consoles come back too, unless
  /// something else holds the screen now. False: the lock is still there.
  Future<bool> suspend({required bool held}) async {
    if (_closed) return false;
    final before = _held;
    // The beat first, or it takes the input again.
    _stopBeat();
    // Then the word on it: nobody may read "held" of a screen that is open.
    _setHeld(false);
    try {
      _letGo();
    } on Object catch (error, trace) {
      warn('could not let go of the screen: $error\n$trace');
      _setHeld(before);
      await arm();
      return false;
    }
    if (!held && policy.disableVt) await vt.back();
    return true;
  }

  /// Lets go for good. A second call waits for the first.
  Future<void> close() => _closing ??= _close();
  Future<void>? _closing;

  Future<void> _close() async {
    _closed = true;
    _stopBeat();
    _guarded(() => _setHeld(false));
    _guarded(_letGo);
    if (policy.disableVt) await vt.back();
  }

  void _letGo() {
    if (policy.kind == GrabKind.global) screen.ungrab();
    screen.hide();
  }

  void _stopBeat() {
    _beat?.cancel();
    _beat = null;
    _blockedSince = null;
    _prompts = const [];
  }

  /// Nothing that fails may end the beat: it is all that keeps the lock up.
  void _guarded(void Function() body) {
    try {
      body();
    } on Object catch (error, trace) {
      warn('the lock goes on after: $error\n$trace');
    }
  }

  void _onBeat() => _guarded(() {
    _beats++;
    if (_beats % _beatsPerPass == 0) return _pass();
    final seen = screen.monitors();
    if (seen != null && !_same(seen, _monitors)) return _pass();
    if (!_held && _beats % _beatsPerGrab == 0) _grab();
  });

  void _pass() {
    _look();
    screen.cover(raise: _prompts.isEmpty);
    _grab();
    if (policy.disableVt && ++_passes % _passesPerVt == 0) {
      unawaited(vt.keepOff());
    }
    // Last: nothing above may end up over a prompt that is let in front.
    _settlePrompts();
  }

  /// No answer from X is no reason to change anything.
  void _look() {
    final seen = screen.monitors();
    if (_blind != (seen == null)) {
      _blind = seen == null;
      warn(
        _blind
            ? 'X does not say which monitors are on; the lock stays as it is'
            : 'X says which monitors are on again',
      );
    }
    if (seen == null || _same(seen, _monitors)) return;
    _monitors = seen;
    warn(
      seen.isEmpty
          ? 'no monitor is on; nothing to draw on, the input stays held'
          : 'monitors: ${seen.map(monitorText).join(', ')}',
    );
    onMonitors(seen);
  }

  void _grab() {
    if (!_global) return;
    if (screen.grab()) {
      _attempts = 0;
      _blockedSince = null;
      if (_prompts.isNotEmpty) {
        _prompts = const [];
        screen.raise();
        warn('the input is held; the lock is in front again');
      }
      return _setHeld(true);
    }
    _setHeld(false);
    if (policy.retry == Duration.zero) {
      _gaveUp = true;
      return warn('the input is not free and the policy asks only once');
    }
    _blockedSince ??= uptime();
    if (++_attempts % policy.logEvery != 0) return;
    if (onBlocked case final told?) return told(_attempts, _prompts);
    warn(
      'another program holds the keyboard or the mouse; '
      'asked for it $_attempts times',
    );
  }

  void _setHeld(bool now) {
    if (_held == now) return;
    _held = now;
    onGrab(held: now);
  }

  void _settlePrompts() {
    final since = _blockedSince;
    if (since == null || uptime() - since < promptPatience) return;
    final before = _prompts;
    _prompts = screen.raisePrompts();
    if (_same(before, _prompts)) return;
    warn(
      _prompts.isEmpty
          ? 'the password prompt is gone; the lock is in front again'
          : 'a password prompt holds the input: ${_prompts.join(', ')}. It is '
                'let in front of the lock so that it can be answered',
    );
  }
}
