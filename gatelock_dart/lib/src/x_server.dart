/// The X server as a process: its socket, its number, its terminal, and
/// whether it answers.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/uptime.dart';

/// Where X puts its sockets.
const String kXSockets = '/tmp/.X11-unix';

const _cookieName = 'MIT-MAGIC-COOKIE-1';
const _noRoomYet = 11; // EAGAIN
final _local = RegExp(r'^(?:unix)?:(\d+)');

/// The socket of the X server of [display]; null when it is on another PC.
String? socketOf(String display, {String sockets = kXSockets}) =>
    switch (_local.firstMatch(display)) {
      null => null,
      final match => '$sockets/X${match[1]}',
    };

Future<RawSocket> _connect(String path) =>
    RawSocket.connect(InternetAddress(path, type: InternetAddressType.unix), 0);

/// The process behind the socket [path]; null when nobody is there.
Future<int?> serverPid(String? path) async {
  if (path == null) return null;
  try {
    final link = await _connect(path);
    try {
      // SO_PEERCRED of SOL_SOCKET: the process, the user, the group.
      final answer = link.getRawOption(RawSocketOption(1, 17, Uint8List(12)));
      final pid = ByteData.sublistView(answer).getInt32(0, Endian.host);
      return pid == 0 ? null : pid;
    } finally {
      await link.close();
    }
  } on IOException {
    return null;
  }
}

/// The fields of `/proc/<pid>/stat` after the command.
List<String> _stat(int pid, String proc) {
  try {
    final text = File('$proc/$pid/stat').readAsStringSync();
    return text.substring(text.lastIndexOf(')') + 1).trim().split(' ');
  } on IOException {
    return const [];
  }
}

/// Whether [pid] cannot run at all: in the kernel for a device, or stopped.
bool isStuck(int pid, {String proc = '/proc'}) =>
    const {'D', 'T', 't'}.contains(_stat(pid, proc).firstOrNull);

/// The virtual terminal that [pid] draws on (`tty7`); empty without one.
String terminalOf(int? pid, {String proc = '/proc'}) {
  if (pid == null) return '';
  final fields = _stat(pid, proc);
  final device = fields.length > 4 ? int.tryParse(fields[4]) ?? 0 : 0;
  final (major, minor) = (device >> 8 & 0xfff, device & 0xff);
  return major == 4 && minor >= 1 && minor <= 63 ? 'tty$minor' : '';
}

/// The start of a talk with an X server, with the password [cookie].
Uint8List _hello(List<int> cookie) {
  final name = cookie.isEmpty ? const <int>[] : ascii.encode(_cookieName);
  List<int> filled(List<int> part) => [
    ...part,
    ...List.filled(-part.length & 3, 0),
  ];
  final head = ByteData(12)
    ..setUint8(0, 0x6c) // The low byte first.
    ..setUint16(2, 11, Endian.little)
    ..setUint16(6, name.length, Endian.little)
    ..setUint16(8, cookie.length, Endian.little);
  return Uint8List.fromList([
    ...head.buffer.asUint8List(),
    ...filled(name),
    ...filled(cookie),
  ]);
}

/// One question to an X server, which is answered or not.
class XQuestion {
  /// Asks the server at the socket [path], with the password [cookie].
  new(String path, {List<int> cookie = const []}) {
    unawaited(_ask(path, _hello(cookie)));
  }

  final Completer<int?> _answer = Completer();
  RawSocket? _link;
  bool _closed = false;

  /// The first byte of the answer: 1 is welcome. Null without a server.
  Future<int?> get answer => _answer.future;

  /// Whether the question is over; a server that has gone ends it too.
  bool get answered => _answer.isCompleted;

  void _done([int? byte]) {
    if (!_answer.isCompleted) _answer.complete(byte);
  }

  Future<void> _ask(String path, Uint8List hello) async {
    RawSocket? link;
    try {
      while (link == null && !_closed) {
        try {
          link = await _connect(path);
        } on SocketException catch (error) {
          // Its queue is full: that is no answer yet.
          if (error.osError?.errorCode != _noRoomYet) return _done();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      if (link == null) return;
      if (_closed) return await link.close().then((_) {});
      _link = link;
      link.write(hello);
      await for (final event in link) {
        if (event == RawSocketEvent.read) {
          _done(link.read(1)?.firstOrNull);
        } else if (event != RawSocketEvent.write) {
          _done();
        }
        if (answered) return;
      }
      _done();
    } on IOException {
      _done();
    } finally {
      await link?.close();
    }
  }

  /// Ends it.
  void close() {
    _closed = true;
    unawaited(_link?.close());
  }
}

/// The passwords for [display] in the bytes of an `Xauthority` file.
List<List<int>> cookiesFor(String display, Uint8List file) {
  final number = _local.firstMatch(display)?[1];
  final found = <List<int>>[];
  final data = ByteData.sublistView(file);
  var at = 2;
  // Null for half an entry: another program is writing the file.
  Uint8List? next() {
    if (at + 2 > file.length) return null;
    final from = at + 2;
    final end = from + data.getUint16(at);
    if (end > file.length) return null;
    at = end;
    return Uint8List.sublistView(file, from, end);
  }

  while (at < file.length) {
    // The host comes first: this socket only leads to this PC.
    final [host, shown, name, cookie] = [next(), next(), next(), next()];
    if (host == null || shown == null || name == null || cookie == null) break;
    at += 2;
    final here = shown.isEmpty || latin1.decode(shown) == number;
    if (here && latin1.decode(name) == _cookieName) found.add(cookie);
  }
  return found;
}

/// Whether the X server that [environment] names lets this user in.
Future<bool> xServerAnswers(
  Map<String, String> environment, {
  String sockets = kXSockets,
  Duration patience = const Duration(seconds: 10),
}) async {
  final display = environment['DISPLAY'] ?? '';
  final path = socketOf(display, sockets: sockets);
  if (path == null) return false;
  final named = environment['XAUTHORITY'] ?? '';
  final file = named.isEmpty ? '${environment['HOME']}/.Xauthority' : named;
  var cookies = <List<int>>[];
  try {
    cookies = cookiesFor(display, File(file).readAsBytesSync());
  } on IOException {
    // Without the file the server may still know the user.
  }
  for (final cookie in [...cookies, const <int>[]]) {
    final question = XQuestion(path, cookie: cookie);
    try {
      if (await question.answer.timeout(patience) == 1) return true;
    } on TimeoutException {
      return false;
    } finally {
      question.close();
    }
  }
  return false;
}

/// Waits until an X server lets this user in, for ever unless [limit] is set.
///
/// A lock service may start before the screen does. False only at the [limit].
/// Whether a monitor is lit is not asked: a dark one is no reason not to lock.
/// The window needs X before Dart starts, so its starter calls this.
Future<bool> waitForXServer({
  Duration? limit,
  Duration interval = const Duration(seconds: 1),
  Future<void> Function(Duration) sleep = Future<void>.delayed,
  Duration Function() uptime = elapsedSoFar,
  Future<bool> Function()? probe,
  Map<String, String>? environment,
  GateLog warn = warnOnStderr,
}) async {
  const heartbeat = Duration(minutes: 5);
  final env = environment ?? Platform.environment;
  final attempt = probe ?? () => xServerAnswers(env);
  final started = uptime();
  var next = heartbeat;
  while (true) {
    final up = await attempt();
    final waited = uptime() - started;
    final text = secondsText(waited);
    if (up) {
      if (waited >= interval) {
        warn('X server answered after ${text}s; arming now');
      }
      return true;
    }
    if (limit != null && waited >= limit) {
      warn(
        'no X server answered within ${secondsText(limit)}s; cannot build a '
        'lock window',
      );
      return false;
    }
    if (waited >= next) {
      warn(
        'no X server on ${env['DISPLAY'] ?? '<unset>'} after ${text}s -- still '
        'waiting, nothing is locked',
      );
      while (next <= waited) {
        next += heartbeat;
      }
    }
    await sleep(interval);
  }
}
