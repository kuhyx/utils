import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A program that did not do its work.
class ProgramError implements Exception {
  /// Creates the error.
  const ProgramError(this.message);

  /// Which program, and why.
  final String message;

  @override
  String toString() => message;
}

/// What went wrong, for a person: a broken file without the name of its class.
String reasonOf(Object error) =>
    error is FormatException ? error.message : '$error';

/// The full path of an installed program, or null when it is not on `PATH`.
String? findProgram(String name) {
  for (final folder in (Platform.environment['PATH'] ?? '').split(':')) {
    final path = '${folder.isEmpty ? '.' : folder}/$name';
    final stat = FileStat.statSync(path);
    if (stat.type == FileSystemEntityType.file && stat.mode & 0x49 != 0) {
      return path;
    }
  }
  return null;
}

/// A running program that uses our terminal.
class Child {
  Child._(this._process) {
    exited = _process.exitCode.then((code) => this.code = code);
  }

  /// Starts a game with [environment] and nothing else around it.
  ///
  /// Dart ignores SIGPIPE and a child would take that over, so `env` sets it
  /// back and then becomes the game. It would read a name with a `=` as a
  /// variable.
  static Future<Child> game(
    List<String> command,
    Map<String, String> environment,
  ) => _start([
    if (!command.first.contains('=')) ...['env', '--default-signal=PIPE', '--'],
    ...command,
  ], environment: environment);

  /// Starts a recorder in a session of its own, so that Ctrl-C does not reach
  /// it. [log] takes all that it says.
  ///
  /// The shell, `setsid` and `nice` each become the next one: the process is
  /// the recorder itself. When the CPU is busy, the game wins.
  static Future<Child> recorder(
    List<String> command, {
    required String log,
    required String nice,
  }) {
    // The shell would say that it cannot write; here the caller hears it.
    File(log).openSync(mode: FileMode.append).closeSync();
    return _start([
      ...['setsid', 'sh', '-c'],
      r'log="$1"; shift; exec nice -n "$0" "$@" >>"$log" 2>&1',
      ...[nice, log, ...command],
    ]);
  }

  static Future<Child> _start(
    List<String> command, {
    Map<String, String>? environment,
  }) async => Child._(
    await Process.start(
      command.first,
      command.sublist(1),
      environment: environment,
      includeParentEnvironment: environment == null,
      mode: ProcessStartMode.inheritStdio,
    ),
  );

  final Process _process;

  /// Completes with the exit code; below zero it is the signal that ended it.
  late final Future<int> exited;

  /// The exit code, or null while it runs.
  int? code;

  /// Its process id.
  int get pid => _process.pid;

  /// Whether it runs.
  bool get running => code == null;

  /// Sends [signal]; nothing when it has ended.
  void send(ProcessSignal signal) => _process.kill(signal);

  /// Waits for its end, [limit] at most; whether it ended.
  Future<bool> endsWithin(Duration limit) async {
    await exited.timeout(limit, onTimeout: () => 0);
    return !running;
  }

  /// SIGINT, so that a recorder finishes its file, and SIGKILL after [grace].
  /// Whether it ended on its own.
  Future<bool> stop(Duration grace) async {
    if (!running) return true;
    send(ProcessSignal.sigint);
    if (await endsWithin(grace)) return true;
    send(ProcessSignal.sigkill);
    await exited;
    return false;
  }
}

/// What [command] prints. Throws a [ProgramError] when it does not start, fails
/// or takes longer than [limit].
Future<String> outputOf(List<String> command, {required Duration limit}) async {
  final name = command.first;
  final Process process;
  try {
    process = await Process.start(name, command.sublist(1));
  } on ProcessException catch (error) {
    throw ProgramError('$name does not start: ${error.message}');
  }
  const decoder = Utf8Decoder(allowMalformed: true);
  final out = process.stdout.transform(decoder).join();
  final err = process.stderr.transform(decoder).join();
  // It may be gone before it reads what it was never told.
  unawaited(process.stdin.close().catchError((Object _) {}));
  var late = false;
  final timer = Timer(limit, () {
    late = true;
    process.kill(ProcessSignal.sigkill);
  });
  final code = await process.exitCode;
  timer.cancel();
  if (late) {
    throw ProgramError('$name did not end in ${limit.inSeconds} s');
  }
  final text = await out;
  final why = (await err).trim();
  if (code == 0) return text;
  throw ProgramError(
    '$name ended with $code${why.isEmpty ? '' : ': ${why.split('\n').last}'}',
  );
}
