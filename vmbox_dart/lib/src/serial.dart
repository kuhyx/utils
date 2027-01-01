/// Runs a command in a guest over the root shell on its serial console.
///
/// That shell goes on through a poweroff, which cuts ssh, and it works when
/// sshd does not. Markers stand around each command: a fixed wait would mix
/// the echo of the next command into the output of this one.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/tools.dart';

const String _prompt = '[root@vmbox';

final RegExp _ansi = RegExp(r'\x1b\[[0-9;?]*[a-zA-Z]');

// The blocks that the login of systemd writes for the terminal.
final RegExp _osc = RegExp(r'\x1b?\]3008;[^\x07\\]*(?:\x07|\\)?');

/// The text in [raw] without what only a terminal reads.
String cleanConsole(List<int> raw) => utf8
    .decode(raw, allowMalformed: true)
    .replaceAll(_ansi, '')
    .replaceAll(_osc, '')
    .replaceAll('\r', '');

/// What the command between the markers [start] and [done] said. The last
/// [start] counts: the console echoes what was typed.
String consoleAnswer(String text, String start, String done) {
  final body = text
      .substring(switch (text.lastIndexOf(start)) {
        -1 => 0,
        final found => found + start.length,
      })
      .split(done)
      .first;
  return pythonStrip(
    pythonSplitLines(
      body,
    ).where((line) => !line.contains(start) && !line.contains(done)).join('\n'),
  );
}

class _Console {
  _Console(this._socket) {
    _socket.listen(
      (chunk) {
        _raw.addAll(chunk);
        _wake();
      },
      onDone: _end,
      onError: (Object _) => _end(),
    );
    unawaited(_socket.done.then<void>((_) {}, onError: (Object _) {}));
  }

  final Socket _socket;
  final List<int> _raw = [];
  Completer<void> _news = Completer<void>();
  bool _ended = false;

  void _wake() {
    if (!_news.isCompleted) _news.complete();
  }

  void _end() {
    _ended = true;
    _wake();
  }

  /// Sends [line] and waits for [count] times [needle]; null without them.
  Future<String?> send(
    String line,
    String needle,
    int count,
    num seconds,
  ) async {
    _raw.clear();
    _socket.write('$line\n');
    final clock = Stopwatch()..start();
    final limit = Duration(milliseconds: (seconds * 1000).round());
    for (;;) {
      final text = cleanConsole(_raw);
      if (needle.allMatches(text).length >= count) return text;
      if (_ended || clock.elapsed >= limit) return null;
      _news = Completer<void>();
      await _news.future.timeout(limit - clock.elapsed, onTimeout: () {});
    }
  }
}

/// Runs [command] on the console of [box] and gives its output, or null when
/// there is no shell. [seconds] bounds both the wait for the shell and the
/// command; else the settings do.
Future<String?> onConsole(Box box, String command, {num? seconds}) async {
  num limit(String name, double other) =>
      seconds?.toDouble() ??
      double.tryParse(box.settings.get(name) ?? '') ??
      other;
  final Socket socket;
  try {
    socket = await Socket.connect(
      InternetAddress(box.console, type: InternetAddressType.unix),
      0,
    );
  } on SocketException {
    return null;
  }
  try {
    final console = _Console(socket);
    final wait = limit('VMBOX_SERIAL_PROMPT_TIMEOUT', 180);
    // An empty line makes a shell that is there say its prompt again.
    if (await console.send('', _prompt, 1, wait) == null) return null;
    final token = [
      for (var count = 0; count < 8; count++) Random.secure().nextInt(16),
    ].map((digit) => digit.toRadixString(16)).join().toUpperCase();
    final start = 'VMBOXS$token';
    final done = 'VMBOXE$token';
    final time = limit('VMBOX_SERIAL_RUN_TIMEOUT', 300);
    // Twice: the echo of the typed line has the marker too.
    final text = await console.send(
      'echo $start; $command; echo RC=\$?; echo $done',
      done,
      2,
      time,
    );
    return text == null
        ? '### TIMEOUT: no end marker after ${time}s ###'
        : consoleAnswer(text, start, done);
  } finally {
    socket.destroy();
  }
}

/// [onConsole], with the output on the screen. 1 when there is no shell.
Future<int> showOnConsole(Box box, String command) async {
  final text = await onConsole(box, command);
  if (text == null) {
    await complain('serial_exec: no root prompt on the console');
    return 1;
  }
  await say(text);
  return 0;
}
