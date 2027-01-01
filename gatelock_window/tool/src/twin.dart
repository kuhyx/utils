/// A running stand-in lock, of either version, and what it has said.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gatelock_window/nested.dart';

/// The version of a lock.
enum Kind {
  /// `gatelock`, with Tk.
  python,

  /// `gatelock_window`, with Flutter.
  dart;

  /// The other one.
  Kind get twin => this == python ? dart : python;
}

/// One lock, as a process.
class Twin {
  new _(this.name, this._process) {
    final heard = _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_heard)
        .asFuture<void>();
    _process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(log.add);
    unawaited(_process.exitCode.then((code) => _code = code));
    unawaited(
      Future.wait([_process.exitCode, heard]).then((_) => _isOver = true),
    );
  }

  /// Starts the lock [app] with [rank], on [display] and in [folder].
  ///
  /// It gets nothing of this session: no home, no bus and no X password.
  static Future<Twin> start(
    Kind kind,
    String app,
    int rank, {
    required String display,
    required String folder,
    List<String> more = const [],
  }) async {
    final here = File.fromUri(Platform.script).parent.parent.path;
    final repo = Directory(here).parent.path;
    final (program, args) = switch (kind) {
      Kind.python => ('/usr/bin/python3', ['$here/tool/twin_lock.py']),
      Kind.dart => (
        '$here/build/linux/x64/release/bundle/gatelock-demo',
        <String>[],
      ),
    };
    final process = await Process.start(
      program,
      [...args, app, '$rank', if (kind == Kind.dart) '--hard', ...more],
      includeParentEnvironment: false,
      environment: {
        'DISPLAY': display,
        'HOME': folder,
        'XDG_RUNTIME_DIR': folder,
        'GATELOCK_RUNTIME_DIR': folder,
        'LC_ALL': 'C.UTF-8',
        'PATH': '/usr/bin',
        'PYTHONDONTWRITEBYTECODE': '1',
        'PYTHONPATH': [
          for (final one in ['gatelock', 'freedays', 'sickdays', 'earned_time'])
            '$repo/$one',
        ].join(':'),
      },
    );
    return Twin._('${kind.name} $app', process);
  }

  /// The version and the app, for the log.
  final String name;

  final Process _process;
  int? _code;
  bool _isOver = false;

  /// What it said, but for the lines that come four times a second.
  final List<String> said = [];

  /// What it wrote for its log.
  final List<String> log = [];

  /// Whether it says that it has the input.
  bool held = false;

  /// Where its button is.
  (int, int)? button;

  void _heard(String line) {
    switch (line.split(' ')) {
      case ['GRAB', final flag]:
        held = flag == '1';
      case ['BTN', final x, final y]:
        button = (int.parse(x), int.parse(y));
      default:
        said.add(line);
    }
  }

  /// The exit code, or minus the signal; null while it runs.
  int? get code => _code;

  /// Whether it runs.
  bool get runs => _code == null;

  /// Whether [isTrue] comes within [limit]. Once this lock has ended and all
  /// that it said is heard, nothing more comes, so it does not wait for it.
  Future<bool> comes(
    FutureOr<bool> Function() isTrue, {
    Duration limit = const Duration(seconds: 20),
  }) async {
    var came = false;
    await becomes(() async {
      // Asked first, so that the last look is after the end of the lock.
      final ended = _isOver;
      came = await isTrue();
      return came || ended;
    }, limit: limit);
    return came;
  }

  /// Whether it is on the screen.
  Future<bool> armed() => says('ARMED');

  /// Whether it says [line] soon, or has said it.
  Future<bool> says(String line) => comes(() => said.contains(line));

  /// Whether it is on the screen and has the input.
  Future<bool> locks() async => await armed() && await comes(() => held);

  /// Whether it ends within [limit].
  Future<bool> ends([Duration limit = const Duration(seconds: 5)]) =>
      becomes(() => !runs, limit: limit);

  /// Asks it to end, or makes it.
  void signal(ProcessSignal signal) => _process.kill(signal);
}
