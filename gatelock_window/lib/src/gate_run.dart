/// The start and the end of a lock app's program.
///
/// GTK needs X before any Dart runs, so the starter of the app has to call
/// `waitForXServer` first.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:gatelock/gatelock.dart';
import 'package:gatelock_window/src/gate_window.dart';

/// The exit code after a signal that came before there was a window: not 0,
/// which could tell a caller that the gate was passed.
const kStoppedEarly = 143;

/// What the body of [runLock] gets.
class GateRun {
  /// Reports to [errors].
  new(this.errors);

  /// Where failures go.
  final ErrorReporter errors;

  /// The window, once [show] was called.
  GateWindow? get window => _window;
  GateWindow? _window;

  /// Draws [app] over [window]. From now on a failure is marked on the window,
  /// and a signal closes it.
  void show(GateWindow window, Widget app) {
    _window = window;
    runApp(app);
  }

  /// One failure must not end the lock: it goes on with a mark.
  void failed(Object error, StackTrace? stack) {
    errors.report('uncaught', error, stack);
    _window?.fail();
  }

  /// Ends in order, or at once when nothing has to be given back.
  void stop(void Function(int code) end) {
    final window = _window;
    if (window == null) return end(kStoppedEarly);
    unawaited(window.close());
  }
}

// Nothing below can run in a test: it ends the process.
// coverage:ignore-start
/// Runs [body] and ends the program with the code that it gives.
void runLock(ErrorReporter errors, Future<int> Function(GateRun run) body) {
  final run = GateRun(errors);
  unawaited(
    runZonedGuarded(() async {
      WidgetsFlutterBinding.ensureInitialized();
      FlutterError.onError = (details) =>
          run.failed(details.exception, details.stack);
      PlatformDispatcher.instance.onError = (error, stack) {
        run.failed(error, stack);
        return true;
      };
      for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
        signal.watch().listen((_) => run.stop(exit));
      }
      unawaited(StallWatch.start(errors));
      var code = 1;
      try {
        code = await body(run);
      } on Object catch (error, stack) {
        run.failed(error, stack);
        // A lock without its rules cannot be passed; the service starts anew.
        await run.window?.close();
      }
      await _flush(stdout);
      await _flush(stderr);
      exit(code);
    }, run.failed),
  );
}

/// A reader that has gone, as in `| head -1`, makes a flush fail or hang.
Future<void> _flush(IOSink output) async {
  try {
    await Future.any([output.done, output.flush()]);
  } on Object catch (_) {
    // Nobody reads it, so there is nobody to tell.
  }
}
// coverage:ignore-end
