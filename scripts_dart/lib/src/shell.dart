import 'dart:convert';
import 'dart:io';

const Utf8Codec _text = Utf8Codec(allowMalformed: true);

/// Ends a script with [code]; what there was to say has been said.
class Stop implements Exception {
  /// Ends with [code].
  const Stop(this.code);

  /// The exit code.
  final int code;
}

/// Runs [script]; a [Stop] in it gives the exit code.
Future<int> orStop(Future<int> Function() script) async {
  try {
    return await script();
  } on Stop catch (stop) {
    return stop.code;
  }
}

/// Says [why] as an error and ends the script with exit code 1.
Never fail(String why) {
  stderr.writeln(why);
  throw const Stop(1);
}

/// The checkout of utils that the launcher lies in: the compiled program lies
/// in `~/.cache`, and cannot tell.
String get utilsHome =>
    Platform.environment['UTILS_HOME'] ?? fail('UTILS_HOME is not set');

/// The home folder.
String get home => Platform.environment['HOME'] ?? fail('HOME is not set');

/// What a program said and how it ended.
typedef Answer = ({int code, String out});

/// Runs a program and takes what it says; its errors are shown or dropped.
/// One that cannot start ends with 127, as in a shell.
Answer ask(String program, List<String> args, {bool showErrors = false}) {
  try {
    final done = Process.runSync(
      program,
      args,
      stdoutEncoding: _text,
      stderrEncoding: _text,
    );
    if (showErrors) stderr.write(done.stderr);
    return (code: done.exitCode, out: trimEnd(done.stdout as String));
  } on ProcessException catch (error) {
    if (showErrors) stderr.writeln('$program: ${error.message}');
    return (code: 127, out: '');
  }
}

/// [ask] for a program that must work: when it fails, so does the script.
String must(String program, List<String> args) {
  final answer = ask(program, args, showErrors: true);
  return answer.code == 0 ? answer.out : throw Stop(answer.code);
}

/// Where the words of a program go.
enum Words {
  /// Both streams are those of this script.
  shown,

  /// Only its errors are shown.
  errorsOnly,

  /// All it says goes to the errors of this script.
  asErrors,
}

/// Runs a program on the streams of this one and gives its exit code.
Future<int> run(
  List<String> command, {
  String? folder,
  Map<String, String> environment = const {},
  Words words = Words.shown,
}) async {
  // What was said before must come before what the program says.
  await stdout.flush();
  await stderr.flush();
  final redirect = switch (words) {
    Words.shown => '',
    Words.errorsOnly => ' >/dev/null',
    Words.asErrors => ' >&2',
  };
  final Process process;
  try {
    process = await Process.start(
      'sh',
      // nosemgrep: dart-shell-c-interpolation -- $redirect is one of three constants above
      ['-c', 'exec "\$@"$redirect', 'sh', ...command],
      workingDirectory: folder,
      environment: environment,
      mode: ProcessStartMode.inheritStdio,
    );
  } on ProcessException {
    stderr.writeln('cannot run ${command.first} in $folder');
    return 127;
  }
  final code = await process.exitCode;
  // A program that a signal ended, as a shell says it.
  return code < 0 ? 128 - code : code;
}

/// Whether a program that [run] runs ends with 0.
Future<bool> passes(
  List<String> command, {
  String? folder,
  Map<String, String> environment = const {},
  Words words = Words.shown,
}) async =>
    await run(
      command,
      folder: folder,
      environment: environment,
      words: words,
    ) ==
    0;

/// Whether all of [steps] work; one that fails is the last one to run.
Future<bool> allOf(List<Future<bool> Function()> steps) async {
  for (final step in steps) {
    if (!await step()) return false;
  }
  return true;
}

/// `$(...)` drops the newlines at the end.
String trimEnd(String text) => text.replaceFirst(RegExp(r'\n+$'), '');

/// The lines of what a program said; none if it said nothing.
List<String> linesOf(String text) => text.isEmpty ? [] : text.split('\n');

/// Each item once, in order.
List<String> sortedOnce(Iterable<String> items) =>
    items.toSet().toList()..sort();
