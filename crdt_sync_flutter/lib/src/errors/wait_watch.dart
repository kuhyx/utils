/// Times a loader on screen (from kartka's `wait_watch.dart`).
library;

import 'package:crdt_sync_flutter/src/errors/app_errors.dart';
import 'package:crdt_sync_flutter/src/errors/slow_wait.dart';
import 'package:material_ui/material_ui.dart';

/// Times how long its [child] (a progress bar) stays on screen and
/// reports a wait over a second as `perf.slow` for [operation], so the PC
/// files a ticket to cut it.
///
/// The one shared hook for every loader: wrap the bar instead of timing
/// the future at each call site. Without [AppErrors.instance] (a bare widget
/// test) it only shows [child].
class WaitWatch extends StatefulWidget {
  /// Watches [child] as a wait on [operation].
  const WaitWatch({required this.operation, required this.child, super.key});

  /// Watches a centred bar. An app with design_system gives its own [child]:
  /// `Center(child: AppProgress())`, which also shows the time.
  const WaitWatch.centered(this.operation, {super.key})
    : child = const Center(
        child: SizedBox(width: 360, child: LinearProgressIndicator()),
      );

  /// What the user waits for, dotted by area (`list.load`). Never an id.
  final String operation;

  /// The loader shown while waiting.
  final Widget child;

  @override
  State<WaitWatch> createState() => _WaitWatchState();
}

class _WaitWatchState extends State<WaitWatch> with WidgetsBindingObserver {
  SlowWaitReporter? _reporter;
  SlowWait? _wait;

  @override
  void initState() {
    super.initState();
    final reporter = _reporter = AppErrors.instance?.waits;
    if (reporter == null) return;
    // Opened with the display off, the app is paused before its first screen
    // and no frame replaces the loader: nobody sees that wait. It starts once
    // the app is shown (null: no state sent yet, the app is starting).
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) {
      _wait = reporter.begin(widget.operation);
    }
    WidgetsBinding.instance.addObserver(this);
  }

  /// A backgrounded app is not a wait the user sees: the wait ends when the
  /// app leaves the foreground and a new one starts when it returns.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _wait ??= _reporter?.begin(widget.operation);
    } else {
      _wait?.end();
      _wait = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _wait?.end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
