/// The lock's window as the app sees it: over every monitor, a strip in a
/// corner, or gone. `GateApp` draws it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gatelock/gatelock.dart';
import 'package:gatelock_window/src/corner_strip.dart';
import 'package:gatelock_window/src/gate_theme.dart';

/// Waits for the turn of a lock; [waitForTurn], or a test.
typedef TakeTurn = Future<Object?> Function(Arbiter arbiter);

/// The longest wait for the app's own teardown. A sync that never answers must
/// not keep the screen locked.
const Duration kClosePatience = Duration(seconds: 10);

/// One lock, from its turn among the lockers to the last thing it gives back.
class GateWindow extends ChangeNotifier {
  /// Nothing is on the screen before [open].
  new({
    required this.screen,
    required this.arbiter,
    VtSwitch? vt,
    this.policy = const GrabPolicy(),
    this.onClose,
    this.onShown,
    this.stripOn,
    this.takeTurn = waitForTurn,
    this.repeat = Timer.periodic,
    this.uptime = elapsedSoFar,
  }) {
    guard = LockGuard(
      screen: screen,
      vt: vt ?? VtSwitch(),
      onMonitors: _onMonitors,
      onGrab: arbiter.setGrabHeld,
      policy: policy,
      onBlocked: GrabBlocked(arbiter, policy).report,
      warn: arbiter.warn,
      repeat: repeat,
      uptime: uptime,
    );
    _stepBack = StepBack(
      arbiter,
      armed: () => guard.armed,
      hide: () => guard.suspend(held: true),
      // The app may have stood the lock down while a stronger one was up.
      rearm: () async {
        if (_wanted) await guard.arm();
      },
      uptime: uptime,
    );
  }

  /// The X server.
  final XScreen screen;

  /// The claim among the other lockers.
  final Arbiter arbiter;

  /// What the lock takes.
  final GrabPolicy policy;

  /// The app's own teardown. It runs once, on every way out, while the screen
  /// is still held, but for [kClosePatience] at most.
  final FutureOr<void> Function()? onClose;

  /// Runs once, when the lock is on the screen and has the input it asks for.
  final VoidCallback? onShown;

  /// The monitor for the strip, or null for none of them now: for an app with a
  /// strip that must not lie over another program. Without it: [main].
  final Monitor? Function(List<Monitor> monitors)? stripOn;

  /// Waits behind the stronger lockers.
  final TakeTurn takeTurn;

  /// Starts what repeats.
  final Repeat repeat;

  /// A clock that only goes forward.
  final Duration Function() uptime;

  /// The hold on the screen.
  late final LockGuard guard;

  late final StepBack _stepBack;
  Timer? _looks;
  Timer? _stripLooks;
  bool _wanted = false;
  bool _opened = false;
  bool _closing = false;
  bool _shown = false;

  /// The monitors to draw on.
  List<Monitor> get monitors => _monitors;
  List<Monitor> _monitors = const [];

  /// The monitor that gets the keys first: the primary one, else the first.
  Monitor? get main {
    for (final one in _monitors) {
      if (one.primary) return one;
    }
    return _monitors.firstOrNull;
  }

  /// What the strip says; null while there is none.
  StripContent? get strip => _strip;
  StripContent? _strip;

  /// The monitor that the strip is on.
  Monitor? get stripMonitor => _stripMonitor;
  Monitor? _stripMonitor;

  /// Whether something failed since [clearFailure]. A failure never ends the
  /// lock, so the app shows a mark for it.
  bool get failed => _failed;
  bool _failed = false;

  final Completer<void> _closed = Completer();

  /// Done when the input, the consoles and the turn are given back.
  Future<void> get closed => _closed.future;

  /// Whether the end has begun.
  bool get closing => _closing;

  void _onMonitors(List<Monitor> seen) {
    _monitors = seen;
    notifyListeners();
  }

  /// Notes a failure; the lock goes on.
  void fail() => _setFailed(true);

  /// Takes the mark of a failure away.
  void clearFailure() => _setFailed(false);

  void _setFailed(bool now) {
    if (_failed == now) return;
    _failed = now;
    notifyListeners();
  }

  /// Waits for its turn, unless [wait] is off, and puts the lock on the
  /// screen. [down] takes the turn only: the lock starts stood down, as after a
  /// restart in the middle of a session.
  Future<void> open({bool wait = true, bool down = false}) async {
    if (_opened) return;
    _opened = true;
    // A failure must not leave the screen open: a lock over another lock is
    // better than none.
    try {
      arbiter.publish();
      if (wait) await takeTurn(arbiter);
      if (_closing) return;
      arbiter.acquireHolder();
    } on Object catch (error, trace) {
      arbiter.warn('no turn, locking now: $error\n$trace');
    }
    if (_closing) return;
    _looks = repeat(kStepBackPause, (_) => unawaited(look()));
    if (!down) await resume();
  }

  /// One look for a stronger lock, and at whether the input came.
  @visibleForTesting
  Future<void> look() async {
    await _stepBack.tick();
    _tellShown();
  }

  void _tellShown() {
    if (_shown || !guard.armed) return;
    if (policy.kind == GrabKind.global &&
        policy.retry != Duration.zero &&
        !guard.held) {
      return;
    }
    _shown = true;
    onShown?.call();
  }

  /// Puts the lock back on the screen after [suspend]. While it has stepped
  /// back for a stronger one, it comes when that one is gone.
  Future<void> resume() async {
    if (_closing) return;
    _wanted = true;
    _endStrip();
    if (_stepBack.suspended) return;
    await guard.arm();
    _tellShown();
  }

  /// Stands the lock down: the screen, the input and the consoles are free, the
  /// claim stays. With [held] another program of the app holds the screen now,
  /// so the consoles stay shut until [freeConsoles], [resume] or the end.
  /// False: the lock is still there.
  Future<bool> suspend({bool held = false}) async {
    if (_closing) return false;
    _wanted = false;
    if (_stepBack.suspended) return true;
    final gone = await guard.suspend(held: held);
    if (!gone) _wanted = true;
    return gone;
  }

  /// Opens the text consoles of a lock that is stood down: what held the screen
  /// in its place is gone. Under a stronger lock they stay shut: they are its.
  Future<void> freeConsoles() async {
    if (_closing || _wanted || _stepBack.suspended || !policy.disableVt) return;
    await guard.vt.back();
  }

  /// Shows the strip while the lock is stood down, and asks [supply] each
  /// second what it says. Null ends the strip, and then [onEnd] runs.
  void showStrip(StripContent? Function() supply, {VoidCallback? onEnd}) {
    _endStrip();
    void show() {
      if (_closing || guard.armed) return;
      final content = supply();
      if (content == null) {
        _endStrip();
        onEnd?.call();
        return;
      }
      _place(content);
    }

    _stripLooks = repeat(kStripPause, (_) => show());
    show();
  }

  void _place(StripContent content) {
    // Over a stronger lock it would hide a part of that one.
    if (outranking(arbiter).isNotEmpty) return _hideStrip();
    _monitors = screen.monitors() ?? _monitors;
    final on = stripOn == null ? main : stripOn!(_monitors);
    if (on == null) return _hideStrip();
    _stripMonitor = on;
    final theme = GateTheme(densityOf(on.area.height));
    _strip = content;
    // Each time: another window may have come over it.
    screen.corner(stripArea(on, content, theme));
    notifyListeners();
  }

  void _hideStrip() {
    if (_strip == null) return;
    _strip = null;
    screen.hide();
    notifyListeners();
  }

  void _endStrip() {
    _stripLooks?.cancel();
    _stripLooks = null;
    _hideStrip();
  }

  /// Gives everything back, once. A second call waits for the first.
  Future<void> close() {
    if (!_closing) {
      _closing = true;
      unawaited(_letGo());
    }
    return closed;
  }

  Future<void> _letGo() async {
    _looks?.cancel();
    // What fails must not keep the steps after it from their turn.
    for (final step in <FutureOr<void> Function()>[
      _endStrip,
      () => Future.sync(() => onClose?.call()).timeout(kClosePatience),
      guard.close,
      arbiter.release,
    ]) {
      try {
        await step();
      } on Object catch (error, trace) {
        arbiter.warn('the lock closes on after: $error\n$trace');
      }
    }
    _closed.complete();
  }
}
