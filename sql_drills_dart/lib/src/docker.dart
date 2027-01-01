import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sql_drills/src/errors.dart';

/// How a program ended and what it printed.
typedef Finished = ({int code, String out, String err});

/// The `docker` command.
final class Docker {
  /// Runs `docker` with the variables of [environment].
  const Docker(this.environment);

  /// The variables it runs with; PATH says where it is.
  final Map<String, String> environment;

  /// How long a command may take.
  static const Duration patience = Duration(seconds: 50);

  /// Runs `docker args`; [extra] is how a password gets there, never by [args].
  Future<Finished> run(
    List<String> args, {
    String? stdin,
    Duration timeout = patience,
    Map<String, String> extra = const {},
  }) async {
    final program = _found();
    if (program == null) throw const EngineError('docker binary not found');
    final done = await runProgram(
      program,
      args,
      environment: {...environment, ...extra},
      stdin: stdin,
      timeout: timeout,
    );
    if (done != null) return done;
    throw EngineError(
      'docker ${args.first} timed out after ${timeout.inSeconds}s',
      timedOut: true,
    );
  }

  /// A query by `docker args`: a timeout speaks of the query.
  Future<Finished> query(
    List<String> args, {
    required Duration timeout,
    String? stdin,
    Map<String, String> extra = const {},
  }) async {
    try {
      return await run(args, stdin: stdin, timeout: timeout, extra: extra);
    } on EngineError catch (error) {
      if (!error.timedOut) rethrow;
      throw EngineError(
        'query timed out after ${timeout.inSeconds}s',
        timedOut: true,
      );
    }
  }

  String? _found() {
    for (final folder in (environment['PATH'] ?? '').split(':')) {
      final path = '$folder/docker';
      final stat = FileStat.statSync(path);
      final runs = stat.mode & 0x49 != 0;
      if (stat.type == FileSystemEntityType.file && runs) return path;
    }
    return null;
  }

  /// `missing`, or a state such as `running` and `exited`.
  Future<String> stateOf(String container) async {
    final found = await run([
      ...['inspect', '-f', '{{.State.Status}}', container],
    ]);
    return found.code == 0 ? found.out.trim() : 'missing';
  }

  /// Starts [container], or has [create] make it.
  Future<void> start(
    String container,
    Future<Finished> Function() create,
  ) async {
    final state = await stateOf(container);
    if (state == 'running') return;
    final done = state == 'missing'
        ? await create()
        : await run(['start', container]);
    if (done.code != 0) {
      throw EngineError('could not start container: ${done.err.trim()}');
    }
  }
}

/// Asks [ready] every [pause] until it says yes or [timeout] is over.
Future<void> waitUntil(
  Future<bool> Function() ready, {
  required String label,
  required Duration timeout,
  required Duration pause,
}) async {
  final watch = Stopwatch()..start();
  while (!await ready()) {
    if (watch.elapsed >= timeout) {
      throw EngineError(
        '$label not ready after ${timeout.inSeconds}s; rerun to keep waiting',
      );
    }
    await Future<void>.delayed(pause);
  }
}

/// Runs a program to its end, or kills it after [timeout] and gives null.
Future<Finished?> runProgram(
  String program,
  List<String> args, {
  required Map<String, String> environment,
  required Duration timeout,
  String? stdin,
}) async {
  final process = await Process.start(
    program,
    args,
    environment: environment,
    includeParentEnvironment: false,
  );
  final out = _text(process.stdout);
  final err = _text(process.stderr);
  // A program that ends without reading its input closes the pipe.
  unawaited(process.stdin.done.then((_) {}, onError: (_) {}));
  if (stdin != null) process.stdin.add(utf8.encode(stdin));
  unawaited(process.stdin.close().then((_) {}, onError: (_) {}));
  try {
    return await (process.exitCode, out, err).wait
        .then((done) => (code: done.$1, out: done.$2, err: done.$3))
        .timeout(timeout);
  } on TimeoutException {
    process.kill(ProcessSignal.sigkill);
    return null;
  }
}

/// What a program prints, with every line ending as `\n`. A byte order mark at
/// the start is part of a cell, and the decoder would drop it.
Future<String> _text(Stream<List<int>> stream) async {
  final bytes = await stream.expand((chunk) => chunk).toList();
  final marked =
      bytes.length > 2 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf;
  final text = utf8.decode(bytes, allowMalformed: true);
  return '${marked ? '\ufeff' : ''}$text'.replaceAll(RegExp(r'\r\n?'), '\n');
}
