import 'dart:convert';
import 'dart:io';

/// The name in messages: the launcher that people call.
const String scriptName = 'gate_stamp.sh';

const Utf8Codec _text = Utf8Codec(allowMalformed: true);

/// Ends the run with [code]; what there was to say has been said.
class Stop implements Exception {
  /// Ends with [code].
  const Stop(this.code);

  /// The exit code.
  final int code;
}

/// What git prints for [args], without the last newlines; null if it fails.
String? git(List<String> args) {
  final done = Process.runSync(
    'git',
    args,
    stdoutEncoding: _text,
    stderrEncoding: _text,
  );
  return done.exitCode == 0 ? trimEnd(done.stdout as String) : null;
}

/// [git] that must work: its error is shown and ends the run.
String mustGit(List<String> args) {
  final done = Process.runSync(
    'git',
    args,
    stdoutEncoding: _text,
    stderrEncoding: _text,
  );
  if (done.exitCode == 0) return trimEnd(done.stdout as String);
  stderr.write(done.stderr);
  throw Stop(done.exitCode);
}

/// `$(...)` drops the newlines at the end.
String trimEnd(String text) => text.replaceFirst(RegExp(r'\n+$'), '');

/// Runs a program on the streams of this one and gives its exit code.
Future<int> runHere(
  String program,
  List<String> args, {
  Map<String, String> environment = const {},
}) async {
  // What was said before must come before what the program says.
  await stdout.flush();
  await stderr.flush();
  return await runApart(program, args, environment: environment);
}

/// [runHere] for a program that writes to a file of its own. Several may run
/// at once, and two flushes of one stream at once are an error.
Future<int> runApart(
  String program,
  List<String> args, {
  Map<String, String> environment = const {},
}) async {
  final Process child;
  try {
    child = await Process.start(
      program,
      args,
      environment: {...environment, 'PWD': Directory.current.path},
      mode: ProcessStartMode.inheritStdio,
    );
  } on ProcessException catch (error) {
    stderr.writeln('$scriptName: cannot run $program: ${error.message}');
    return 127;
  }
  final code = await child.exitCode;
  // A program that a signal ended, as a shell says it.
  return code < 0 ? 128 - code : code;
}

/// The hash of the tree of [ref].
String? treeOf(String ref) =>
    git(['rev-parse', '--verify', '--quiet', '$ref^{tree}']);

/// The tracked files that differ from HEAD, one per line.
String dirtyFiles() =>
    mustGit(['status', '--porcelain', '--untracked-files=no']);

/// The start of a hash, for people.
String short(String hash) => hash.length > 12 ? hash.substring(0, 12) : hash;
