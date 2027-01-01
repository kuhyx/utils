/// Talks to a running qemu over its QMP socket.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:vmbox/src/tools.dart';

/// Why qemu did not do what it was asked.
class QmpError implements Exception {
  /// The reason [why].
  const QmpError(this.why);

  /// A line for the user.
  final String why;

  @override
  String toString() => 'qmp: $why';
}

/// A connection that takes commands.
class Qmp {
  Qmp._(this._socket)
    : _lines = StreamIterator(
        const Utf8Decoder(
          allowMalformed: true,
        ).bind(_socket).transform(const LineSplitter()),
      );

  /// Connects to the socket at [path]. An answer may take 20 seconds.
  static Future<Qmp> open(String path) async {
    final Qmp qmp;
    try {
      qmp = Qmp._(await _connect(path));
    } on SocketException catch (error) {
      throw QmpError(
        FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound
            ? 'no such socket: $path (is the sandbox running?)'
            : 'cannot connect to $path: ${error.osError?.message}',
      );
    }
    try {
      await qmp._next('greeting');
      await qmp.call('qmp_capabilities');
    } on QmpError {
      qmp.close();
      rethrow;
    }
    return qmp;
  }

  final Socket _socket;
  final StreamIterator<String> _lines;

  /// Runs [command] and gives its answer; events in between are left out.
  Future<Object?> call(String command, [Map<String, Object?>? words]) async {
    _socket.write('${jsonEncode({'execute': command, 'arguments': ?words})}\n');
    for (;;) {
      final message = jsonDecode(await _next(command));
      if (message is! Map<String, Object?>) continue;
      if (message['error'] case final Object error) {
        throw QmpError(
          '${error is Map<String, Object?> ? error['desc'] ?? error : error}',
        );
      }
      if (message.containsKey('return')) return message['return'];
    }
  }

  Future<String> _next(String during) async {
    try {
      if (await _lines.moveNext().timeout(const Duration(seconds: 20))) {
        return _lines.current;
      }
    } on TimeoutException {
      throw QmpError("no answer to '$during'");
    } on SocketException {
      // Closed, said below.
    }
    throw QmpError("connection closed during '$during'");
  }

  /// Ends the connection.
  void close() => _socket.destroy();
}

Future<Socket> _connect(String path) async {
  final socket = await Socket.connect(
    InternetAddress(path, type: InternetAddressType.unix),
    0,
  );
  // A write to a qemu that is gone is an error here; the next read says it.
  unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
  return socket;
}

/// Sends one [command] to the socket at [path] and says whether that worked.
/// The reason of a failure goes to stderr unless [quiet].
Future<bool> qmpDo(
  String path,
  String command, {
  Map<String, Object?>? words,
  bool quiet = false,
}) async {
  Qmp? qmp;
  try {
    qmp = await Qmp.open(path);
    await qmp.call(command, words);
    return true;
  } on QmpError catch (error) {
    if (!quiet) await complain('$error');
    return false;
  } finally {
    qmp?.close();
  }
}

/// Writes each event of the qemu behind the socket [from] to the file [to],
/// until qemu ends.
///
/// It runs as a program of its own from the start of a sandbox: a guest that
/// powers off takes qemu with it, so who comes later sees no event at all.
Future<int> record(String from, String to) async {
  final socket = await _connectSoon(from);
  if (socket == null) return 1;
  final lines = StreamIterator(
    const Utf8Decoder(
      allowMalformed: true,
    ).bind(socket).transform(const LineSplitter()),
  );
  final out = File(to).openSync(mode: FileMode.append);
  // `vm reset` and a second qemu may change the file: always write at its end.
  void emit(Map<String, Object?> message) => out
    ..setPositionSync(out.lengthSync())
    ..writeStringSync('${pythonJsonEncode(message)}\n')
    ..flushSync();

  await lines.moveNext(); // The greeting.
  socket.write('{"execute": "qmp_capabilities"}\n');
  for (var count = 0; count < 20 && await lines.moveNext(); count++) {
    final message = jsonDecode(lines.current);
    if (message is Map && message.keys.any({'return', 'error'}.contains)) break;
  }
  emit({'event': '_RECORDER_READY', 'timestamp': _now()});
  try {
    while (await lines.moveNext()) {
      final Object? message;
      try {
        message = jsonDecode(lines.current);
      } on FormatException {
        continue;
      }
      if (message is Map<String, Object?> && message.containsKey('event')) {
        emit(message);
      }
    }
    emit({'event': '_RECORDER_EOF', 'timestamp': _now()});
  } on SocketException catch (error) {
    emit({
      'event': '_RECORDER_ERROR',
      'data': {'error': '$error'},
      'timestamp': _now(),
    });
  }
  out.closeSync();
  socket.destroy();
  return 0;
}

/// Connects as soon as qemu made the socket, within 30 seconds.
Future<Socket?> _connectSoon(String path) async {
  for (var tries = 0; tries < 300; tries++) {
    try {
      return await _connect(path);
    } on SocketException {
      await sleep(0.1);
    }
  }
  await complain('recorder: could not connect to $path');
  return null;
}

Map<String, int> _now() {
  final now = DateTime.now().microsecondsSinceEpoch;
  return {'seconds': now ~/ 1000000, 'microseconds': now % 1000000};
}
