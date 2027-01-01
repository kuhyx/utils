/// Words on the screen and programs of the system.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Ends the program with [code]; what there is to say is said before.
class Stop implements Exception {
  /// An end with [code].
  const Stop(this.code);

  /// The exit code.
  final int code;
}

final bool _colour = stdout.hasTerminal;

String _paint(int colour, String text) =>
    _colour ? '\x1b[0;${colour}m$text\x1b[0m' : text;

const Symbol _noOut = #vmboxNoOut;
const Symbol _noErr = #vmboxNoErr;

/// Runs [body] with its own words thrown away: those for stdout, and with
/// [errors] those for stderr too.
Future<T> hushed<T>(Future<T> Function() body, {bool errors = false}) =>
    runZoned(body, zoneValues: {_noOut: true, if (errors) _noErr: true});

/// [text] on stdout as it is. It is out before the next program says a word.
Future<void> put(String text) async {
  if (Zone.current[_noOut] == true) return;
  try {
    stdout.write(text);
    await stdout.flush();
  } on FileSystemException {
    // The reader is gone, as in `vm list | head -1`.
    throw const Stop(141);
  }
}

/// A line on stdout.
Future<void> say(String line) => put('$line\n');

/// What happens now.
Future<void> log(String line) => say('${_paint(34, '==>')} $line');

/// What went well.
Future<void> ok(String line) => say('${_paint(32, ' ok ')} $line');

/// What may be wrong, on stderr.
Future<void> warn(String line) => complain('${_paint(33, ' warn')} $line');

/// A line on stderr.
Future<void> complain(String line) async {
  if (Zone.current[_noErr] == true) return;
  stderr.writeln(line);
  await stderr.flush();
}

/// Says what is wrong and ends with code 1.
Future<Never> die(String why) async {
  await complain('${_paint(31, 'error')} $why');
  throw const Stop(1);
}

/// Runs [program] on the terminal of this one and gives its exit code.
///
/// [closed] gives it an empty stdin; [out] and [err] say whether its words
/// reach the screen. A shell does that, so the rest stays a real terminal.
Future<int> show(
  String program,
  List<String> args, {
  bool closed = false,
  bool out = true,
  bool err = true,
}) async {
  final process = await open(program, args, closed: closed, out: out, err: err);
  return codeOf(await process.exitCode);
}

/// Starts [program] as [show] does and does not wait for its end.
Future<Process> open(
  String program,
  List<String> args, {
  bool closed = false,
  bool out = true,
  bool err = true,
}) {
  final noOut = !out || Zone.current[_noOut] == true;
  final noErr = !err || Zone.current[_noErr] == true;
  final redirects = [
    if (closed) '</dev/null',
    if (noOut) '>/dev/null',
    if (noErr) '2>/dev/null',
  ].join(' ');
  return Process.start('sh', [
    ...['-c', 'exec "\$@" $redirects', 'sh', program],
    ...args,
  ], mode: ProcessStartMode.inheritStdio);
}

/// Like [show], but a failure ends this program with the same code.
Future<void> must(String program, List<String> args) async {
  final code = await show(program, args);
  if (code != 0) throw Stop(code);
}

/// What [program] says, without the line ends after it, and its exit code.
/// Its error words are shown unless [quiet]. Its stdin is empty.
Future<({int code, String text})> ask(
  String program,
  List<String> args, {
  bool quiet = false,
}) async {
  const words = Utf8Codec(allowMalformed: true);
  try {
    final done = await Process.run(
      program,
      args,
      stdoutEncoding: words,
      stderrEncoding: words,
    );
    final errors = done.stderr as String;
    if (!quiet && errors.isNotEmpty && Zone.current[_noErr] != true) {
      stderr.write(errors);
      await stderr.flush();
    }
    final text = (done.stdout as String).replaceFirst(RegExp(r'\n+$'), '');
    return (code: codeOf(done.exitCode), text: text);
  } on ProcessException catch (error) {
    if (!quiet) await complain('$program: ${error.message}');
    return (code: 127, text: '');
  }
}

/// What [program] says; a failure ends this program with the same code.
Future<String> askMust(
  String program,
  List<String> args, {
  bool quiet = false,
}) async {
  final done = await ask(program, args, quiet: quiet);
  if (done.code != 0) throw Stop(done.code);
  return done.text;
}

/// Dart gives a program that a signal ended a code below zero.
int codeOf(int code) => code < 0 ? 128 - code : code;

/// The size of [path] as people read it, by `du -sh`.
Future<String> sizeOf(String path) async =>
    (await ask('du', ['-sh', path], quiet: true)).text.split('\t').first;

/// The SHA-256 of the file at [path]. By the program: it is much faster.
Future<String> hashOf(String path) async =>
    (await askMust('sha256sum', [path])).split(' ').first;

/// Whether a program called [name] is on the PATH.
bool hasProgram(String name, Map<String, String> env) =>
    (env['PATH'] ?? '').split(':').any((folder) {
      final found = File('$folder/$name').statSync();
      return found.type == FileSystemEntityType.file &&
          found.mode & 0x49 != 0; // 0111
    });

/// The time in whole seconds.
int nowSeconds() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// Waits [seconds].
Future<void> sleep(num seconds) =>
    Future<void>.delayed(Duration(milliseconds: (seconds * 1000).round()));

/// Whether the process [pid] is there.
bool isAlive(int? pid) => pid != null && Directory('/proc/$pid').existsSync();

/// Asks [check] each second until it says no, at most [seconds] times.
Future<void> waitWhile(bool Function() check, int seconds) async {
  for (var waited = 0; waited < seconds && check(); waited++) {
    await sleep(1);
  }
}
