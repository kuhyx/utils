/// Adds up the time in which the X server was stuck and answered nobody.
///
/// A window waits for X on its own thread, so a look at X from there comes too
/// late. This looks from a second isolate.
library;

import 'dart:async';
import 'dart:isolate';

import 'package:gatelock/src/uptime.dart';
import 'package:gatelock/src/x_server.dart';

/// Between two looks.
const Duration kServerLook = Duration(milliseconds: 250);

/// Asks the server once the window is late, and counts what it did not answer.
class ServerWatch {
  /// Watches the process [pid] at the socket [path], from [patience] on.
  new(
    this.path,
    this.pid,
    this.patience, {
    this.uptime = elapsedSoFar,
    this.stuck = isStuck,
    this.ask = XQuestion.new,
  }) : _beat = uptime();

  /// The socket of the server.
  final String path;

  /// Its process.
  final int pid;

  /// How late the window must be before the server is asked.
  final Duration patience;

  /// A clock that only goes forward.
  final Duration Function() uptime;

  /// Whether a process cannot run.
  final bool Function(int pid) stuck;

  /// Puts a question.
  final XQuestion Function(String path) ask;

  Duration _beat;
  Duration _asked = Duration.zero;
  Duration _held = Duration.zero;
  XQuestion? _question;
  int _looks = 0;
  int _stuck = 0;

  /// Asks when the window is late, or sees whether the answer has come.
  void look() {
    if (uptime() - _beat <= patience) return;
    if (_question case final question?) {
      if (!question.answered) {
        _looks++;
        if (stuck(pid)) _stuck++;
        return;
      }
      _settle();
    }
    _question = ask(path);
    _asked = uptime();
    _looks = _stuck = 0;
  }

  /// The window runs; gives how long the server was stuck since the last call.
  Duration beat() {
    _beat = uptime();
    _settle();
    final held = _held;
    _held = Duration.zero;
    return held;
  }

  /// An answer that was there at the first look counts nothing.
  void _settle() {
    final question = _question;
    if (question == null) return;
    question.close();
    _question = null;
    if (_looks > 0 && _stuck * 2 >= _looks) _held += uptime() - _asked;
  }
}

typedef _Start = ({SendPort back, String path, int pid, Duration patience});

void _run(_Start start) {
  final watch = ServerWatch(start.path, start.pid, start.patience);
  final inbox = ReceivePort()
    ..listen((message) {
      final held = watch.beat();
      if (message case final SendPort back) back.send(held);
    });
  start.back.send(inbox.sendPort);
  Timer.periodic(kServerLook, (_) => watch.look());
}

/// A [ServerWatch] in an isolate of its own.
class ServerWatcher {
  new _(this._isolate, this._beats);

  /// Starts it for the server [pid] at [path].
  static Future<ServerWatcher> start(
    String path,
    int pid,
    Duration patience,
  ) async {
    final first = ReceivePort();
    final isolate = await Isolate.spawn(_run, (
      back: first.sendPort,
      path: path,
      pid: pid,
      patience: patience,
    ), debugName: 'server-watch');
    return ServerWatcher._(isolate, await first.first as SendPort);
  }

  final Isolate _isolate;
  final SendPort _beats;

  /// The window runs.
  void beat() => _beats.send(null);

  /// The window runs again after a stall; how long the server was stuck in it.
  /// Zero when the watch does not say.
  Future<Duration> stuckSince() async {
    final back = ReceivePort();
    _beats.send(back.sendPort);
    try {
      return await back.first.timeout(const Duration(seconds: 2)) as Duration;
    } on TimeoutException {
      return Duration.zero;
    } finally {
      back.close();
    }
  }

  /// Ends it.
  void stop() => _isolate.kill(priority: Isolate.immediate);
}
