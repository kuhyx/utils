import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// What a program left: its exit code, and its two outputs, trimmed.
typedef Said = ({int code, String out, String err});

/// Runs [program] until it ends, [input] on its stdin.
///
/// One that takes longer than [limit] is killed: a [TimeoutException]. Throws
/// a [ProcessException] if there is no such program.
Future<Said> run(
  String program,
  List<String> arguments, {
  Map<String, String>? environment,
  Duration limit = const Duration(minutes: 2),
  Stream<List<int>>? input,
}) async {
  final process = await Process.start(
    program,
    arguments,
    environment: environment,
    includeParentEnvironment: environment == null,
  );
  final out = _Gathered(process.stdout);
  final err = _Gathered(process.stderr);
  unawaited(_feed(process.stdin, input));
  try {
    final code = await process.exitCode.timeout(limit);
    return (
      code: code,
      out: await out.text.timeout(limit),
      err: await err.text.timeout(limit),
    );
  } on TimeoutException {
    process.kill(ProcessSignal.sigkill);
    // A child of it may keep the pipes open, and with them this program.
    await out.stop();
    await err.stop();
    throw TimeoutException(
      '$program ${arguments.first}: no end in ${limit.inSeconds} s',
    );
  }
}

Future<void> _feed(IOSink stdin, Stream<List<int>>? input) async {
  try {
    if (input != null) await stdin.addStream(input);
    await stdin.close();
  } on IOException {
    // It ended before it read all; its exit code says why.
  }
}

class _Gathered {
  _Gathered(Stream<List<int>> stream) {
    _reader = stream.listen(_bytes.add, onDone: _done.complete);
  }

  final BytesBuilder _bytes = BytesBuilder();
  final Completer<void> _done = Completer();
  late final StreamSubscription<List<int>> _reader;

  Future<String> get text async {
    await _done.future;
    return utf8.decode(_bytes.takeBytes(), allowMalformed: true).trim();
  }

  Future<void> stop() => _reader.cancel();
}
