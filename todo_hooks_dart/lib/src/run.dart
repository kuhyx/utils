import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// How a program ended; `code` is null when its time was up.
typedef Ended = ({int? code, String out, String err});

const Utf8Codec _text = Utf8Codec(allowMalformed: true);

/// Runs [program] in [folder] with nothing on stdin, for [patience] at most.
///
/// Throws a [ProcessException] when it does not start.
Future<Ended> runFor(
  Duration patience,
  String program,
  List<String> args, {
  required String folder,
  required Map<String, String> environment,
}) async {
  final process = await Process.start(
    program,
    args,
    workingDirectory: folder,
    environment: environment,
    includeParentEnvironment: false,
  );
  // It may end before it reads this.
  process.stdin.done.ignore();
  process.stdin.close().ignore();
  final out = process.stdout.transform(_text.decoder).join();
  final err = process.stderr.transform(_text.decoder).join();
  try {
    final said = await Future.wait([out, err]).timeout(patience);
    return (code: await process.exitCode, out: said.first, err: said.last);
  } on TimeoutException {
    process.kill(ProcessSignal.sigkill);
    return (code: null, out: '', err: '');
  }
}
