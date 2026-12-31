/// How a lock takes the keyboard and the mouse.
enum GrabKind {
  /// It does not take them.
  none,

  /// Only from the other windows of this program.
  local,

  /// From every program.
  global,
}

/// The two usual kinds of lock.
enum LockMode {
  /// On top and typeable, and the window manager can still leave it.
  soft,

  /// Without the window manager, with a global grab and no terminal switch.
  hard,
}

/// How the lock takes and keeps the grab.
///
/// A part that is left out follows the [LockMode].
class GrabPolicy {
  /// The policy of [mode], with the parts that are given.
  const new({
    LockMode mode = LockMode.hard,
    GrabKind? kind,
    bool? disableVt,
    bool? unmanaged,
    this.retry,
    this.logEvery = 25,
    this.preemptWeakerHolder = false,
  }) : kind = kind ?? (mode == LockMode.hard ? GrabKind.global : GrabKind.none),
       disableVt = disableVt ?? mode == LockMode.hard,
       unmanaged = unmanaged ?? mode == LockMode.hard;

  /// What it takes.
  final GrabKind kind;

  /// Whether Ctrl+Alt+Fn is switched off.
  final bool disableVt;

  /// Whether the window manager must leave the window alone.
  ///
  /// One window per screen needs this: a manager moves a window as it likes.
  final bool unmanaged;

  /// The wait after a global grab that failed.
  ///
  /// Null tries for ever, each 200 ms. Zero tries once and then takes a local
  /// grab.
  final Duration? retry;

  /// How many failed tries there are for one line in the log.
  final int logEvery;

  /// Whether a weaker locker that has the grab is asked to end (SIGTERM).
  ///
  /// Keep it off in a lock that enforces something: a stronger one that may end
  /// it would open the PC with nothing done. Only a lock whose own end does no
  /// harm, or that outranks all others, may turn it on.
  final bool preemptWeakerHolder;
}
