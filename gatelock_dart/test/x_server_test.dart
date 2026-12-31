@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'twin.dart';

/// An `Xauthority` entry: the display, the kind of password, the password.
List<int> _entry(String display, String kind, List<int> cookie) => [
  1, 0, // The kind of host.
  for (final part in [
    ascii.encode('host'),
    ascii.encode(display),
    ascii.encode(kind),
    cookie,
  ]) ...[part.length >> 8, part.length & 0xff, ...part],
];

const _kind = 'MIT-MAGIC-COOKIE-1';
final List<int> _cookie = List.generate(16, (i) => i + 1);

void main() {
  late Directory dir;
  setUp(() => dir = tempFolder());

  /// A server that lets in who knows the cookie; a mute one says nothing.
  Future<List<List<int>>> serve({bool mute = false}) async {
    final asked = <List<int>>[];
    final server = await ServerSocket.bind(
      InternetAddress('${dir.path}/X7', type: InternetAddressType.unix),
      0,
    );
    addTearDown(server.close);
    server.listen((link) {
      link.listen((bytes) {
        asked.add(bytes);
        if (mute) return;
        final known = bytes.length > 12;
        link.add([if (known) 1 else 0, 0, 11, 0]);
        unawaited(link.close());
      }, onError: (_) {});
    });
    return asked;
  }

  Map<String, String> login(List<int> authority) {
    final file = File('${dir.path}/auth')..writeAsBytesSync(authority);
    return {'DISPLAY': ':7.0', 'XAUTHORITY': file.path};
  }

  test('the socket of a display on this PC', () {
    expect(socketOf(':7.0', sockets: '/x'), '/x/X7');
    expect(socketOf('unix:12', sockets: '/x'), '/x/X12');
    expect(socketOf('far:0'), isNull);
    expect(socketOf(''), isNull);
  });

  test('the process behind a socket', () async {
    await serve();
    expect(await serverPid('${dir.path}/X7'), pid);
    expect(await serverPid('${dir.path}/X8'), isNull);
    expect(await serverPid(null), isNull);
  });

  test('the state and the terminal of a process', () {
    void stat(int pid, String text) => File('${dir.path}/$pid/stat')
      ..parent.createSync()
      ..writeAsStringSync(text);
    stat(1, '1 (X (o) rg) D 1 1 1 1031 -1 4194560');
    stat(2, '2 (Xvfb) S 1 1 1 0 -1 4194560');
    stat(3, '3 (sh) S 1 1 1 34816 -1 4194560');
    stat(4, '4 (tty) T 1 1 1 1024 -1 4194560');
    final proc = dir.path;
    expect(
      [for (var i = 1; i < 6; i++) isStuck(i, proc: proc)],
      [
        true, false, false, true, false, //
      ],
    );
    expect(
      [for (var i = 1; i < 6; i++) terminalOf(i, proc: proc)],
      [
        'tty7', '', '', '', '', //
      ],
    );
    expect(terminalOf(null), '');
  });

  test('the passwords of one display', () {
    final file = Uint8List.fromList([
      ..._entry('7', _kind, [1]),
      ..._entry('8', _kind, [2]),
      ..._entry('', _kind, [3]),
      ..._entry('7', 'XDM-AUTHORIZATION-1', [4]),
      ..._entry('7', _kind, [5]),
    ]);
    expect(cookiesFor(':7', file), [
      [1],
      [3],
      [5],
    ]);
    for (var size = 0; size < file.length; size++) {
      // Another program is writing the file.
      final part = cookiesFor(':7', Uint8List.sublistView(file, 0, size));
      expect(part.length, lessThan(3), reason: '$size');
    }
  });

  test('a server lets in who knows the password', () async {
    final asked = await serve();
    final env = login(_entry('7', _kind, _cookie));
    expect(await xServerAnswers(env, sockets: dir.path), isTrue);
    expect(asked.single, [
      0x6c, 0, 11, 0, 0, 0, 18, 0, 16, 0, 0, 0, //
      ...ascii.encode(_kind), 0, 0, ..._cookie,
    ]);
    final stranger = login(const []);
    expect(await xServerAnswers(stranger, sockets: dir.path), isFalse);
    expect(asked.last, hasLength(12));
  });

  test('no server, a mute one and one elsewhere are no answer', () async {
    final env = login(const []);
    expect(await xServerAnswers(env, sockets: dir.path), isFalse);
    expect(await xServerAnswers({'DISPLAY': 'far:0'}), isFalse);
    expect(await xServerAnswers({'HOME': dir.path}), isFalse);
    await serve(mute: true);
    const patience = Duration(milliseconds: 50);
    expect(
      await xServerAnswers(env, sockets: dir.path, patience: patience),
      isFalse,
    );
  });

  test('waits for the server and says so every five minutes', () async {
    final log = <String>[];
    var now = Duration.zero;
    Future<bool> wait(int from, {Duration? limit}) => waitForXServer(
      probe: () async => now >= Duration(seconds: from),
      uptime: () => now,
      sleep: (pause) async => now += pause,
      environment: const {'DISPLAY': ':7'},
      limit: limit,
      warn: log.add,
    );
    expect(await wait(0), isTrue);
    expect(log, isEmpty);
    expect(await wait(700), isTrue);
    expect(log, [
      'no X server on :7 after 300s -- still waiting, nothing is locked',
      'no X server on :7 after 600s -- still waiting, nothing is locked',
      'X server answered after 700s; arming now',
    ]);
    log.clear();
    expect(await wait(9999, limit: const Duration(seconds: 5)), isFalse);
    expect(log.single, startsWith('no X server answered within 5s'));
  });
}
