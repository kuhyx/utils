/// Words on the screen and programs of the system.
library;

import 'dart:convert';
import 'dart:io';

/// Ends the program with [code]; what there is to say is said before.
class Stop implements Exception {
  /// An end with [code].
  const Stop(this.code);

  /// The exit code.
  final int code;
}

/// A line on stdout. It is out before a program that starts next says a word.
Future<void> say(String line) async {
  stdout.writeln(line);
  await stdout.flush();
}

/// A line on stderr, out at once as well.
Future<void> warn(String line) async {
  stderr.writeln(line);
  await stderr.flush();
}

/// Says what is wrong and ends with code 1.
Future<Never> die(String why) async {
  await warn('guardctl: error: $why');
  throw const Stop(1);
}

/// Runs [program] on the terminal of this one and gives its exit code.
Future<int> show(String program, List<String> args) async {
  try {
    final process = await Process.start(
      program,
      args,
      mode: ProcessStartMode.inheritStdio,
    );
    return _code(await process.exitCode);
  } on ProcessException catch (error) {
    await warn('guardctl: $program: ${error.message}');
    return 127;
  }
}

/// Like [show], but a failure ends this program with the same code.
Future<void> must(String program, List<String> args) async {
  final code = await show(program, args);
  if (code != 0) throw Stop(code);
}

/// Runs [program] without its error words and gives its exit code.
Future<int> hush(String program, List<String> args) async {
  final done = await ask(program, args, quiet: true);
  if (done.text.isNotEmpty) await say(done.text);
  return done.code;
}

/// What [program] says, without the line ends after it, and its exit code.
Future<({int code, String text})> ask(
  String program,
  List<String> args, {
  bool quiet = false,
}) async {
  try {
    final done = await Process.run(
      program,
      args,
      stdoutEncoding: const Utf8Codec(allowMalformed: true),
      stderrEncoding: const Utf8Codec(allowMalformed: true),
    );
    if (!quiet) {
      stderr.write(done.stderr);
      await stderr.flush();
    }
    final text = (done.stdout as String).replaceFirst(RegExp(r'\n+$'), '');
    return (code: _code(done.exitCode), text: text);
  } on ProcessException catch (error) {
    if (!quiet) await warn('guardctl: $program: ${error.message}');
    return (code: 127, text: '');
  }
}

/// Dart gives a program that a signal ended a code below zero.
int _code(int code) => code < 0 ? 128 - code : code;

/// Whether something is at [path], at the end of its links.
bool exists(String path) =>
    FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

/// The folder that holds [path].
String folderOf(String path) => File(path).parent.path;

/// Makes the folder [path] and those above it.
void makeFolder(String path) => Directory(path).createSync(recursive: true);

/// Deletes the file or link at [path]; nothing there is fine.
void remove(String path) {
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return;
  if (type == FileSystemEntityType.link) {
    Link(path).deleteSync();
  } else {
    File(path).deleteSync();
  }
}

/// Whether both files can be read and hold the same bytes.
bool sameBytes(String one, String other) {
  try {
    final a = File(one).readAsBytesSync();
    final b = File(other).readAsBytesSync();
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  } on FileSystemException {
    return false;
  }
}
