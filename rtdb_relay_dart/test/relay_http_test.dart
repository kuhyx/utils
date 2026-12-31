@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:test/test.dart';

import 'support/live_rtdb.dart' show eventually, token;
import 'support/loopback_server.dart';

void main() {
  const short = Duration(milliseconds: 60);
  late LoopbackServer server;
  late http.Client client;

  setUp(() async {
    server = await LoopbackServer.start();
    client = relayHttpClient(silence: short, streamSilence: short * 5);
  });
  tearDown(() async {
    client.close();
    await server.close();
  });

  Uri url([String? base]) => Uri.parse('${base ?? server.base}/x?auth=$token');
  Matcher failure([String part = '']) => throwsA(
    isA<http.ClientException>().having(
      describeError,
      'log line',
      allOf(contains(part), isNot(contains(token)), isNotEmpty),
    ),
  );

  test('it passes the call and the answer on', () async {
    server.reply = (out) async {
      out
        ..statusCode = 201
        ..headers.set('etag', 'e1')
        ..write('done');
      await out.close();
    };
    final answer = await client.put(
      url(),
      headers: {'if-match': 'e0'},
      body: 'ż',
    );
    expect((answer.statusCode, answer.body), (201, 'done'));
    expect(answer.headers['etag'], 'e1');
    final seen = server.seen.single;
    expect((seen.method, seen.body), ('PUT', 'ż'));
    expect(seen.headers.value('if-match'), 'e0');
  });

  test('a silent server is a network error, and is dropped', () async {
    final gone = Completer<void>();
    server.reply = (out) async {
      final socket = await out.detachSocket(writeHeaders: false);
      socket.listen((_) {}, onDone: gone.complete, onError: (_) {});
    };
    await expectLater(client.get(url()), failure('no answer in 0 s'));
    await gone.future.timeout(const Duration(seconds: 10));
  });

  test('so is one that stops in the middle', () async {
    server.reply = (out) async {
      out
        ..bufferOutput = false
        ..write('half');
      await out.flush();
    };
    await expectLater(client.get(url()), failure('no answer in 0 s'));
  });

  test('a stream may be silent for longer', () async {
    server.reply = (out) async {
      out
        ..bufferOutput = false
        ..write('a');
      await out.flush();
      await Future<void>.delayed(short * 2);
      out.write('b');
      await out.flush();
    };
    final request = http.Request('GET', url())
      ..headers['Accept'] = 'text/event-stream';
    final answer = await client.send(request);
    final chunks = <String>[];
    Object? error;
    answer.stream.listen(
      (bytes) => chunks.add(String.fromCharCodes(bytes)),
      onError: (Object e) => error = e,
    );
    await eventually(() => error != null);
    expect(chunks.join(), 'ab');
    expect(error, isA<http.ClientException>());
  });

  test('nothing listens, and a broken connection', () async {
    final port = await freePort();
    await expectLater(client.get(url('http://127.0.0.1:$port')), failure());
    server.reply = (out) async =>
        (await out.detachSocket(writeHeaders: false)).destroy();
    await expectLater(client.get(url()), failure());
  });

  test('the caller can abort', () async {
    server.reply = (_) => Completer<void>().future;
    final slow = relayHttpClient();
    addTearDown(slow.close);
    final abort = Completer<void>();
    final sent = slow.send(
      http.AbortableRequest('GET', url(), abortTrigger: abort.future),
    );
    unawaited(
      eventually(() => server.seen.isNotEmpty).then((_) => abort.complete()),
    );
    await expectLater(sent, throwsA(isA<http.ClientException>()));
  });

  test('a log line never has the token in it', () {
    final uri = url();
    for (final error in <Object>[
      http.ClientException('gone', uri),
      HttpException('gone', uri: uri),
      const RtdbError('refused'),
      StateError('at $uri'),
      FormatException('bad', '$uri'),
    ]) {
      expect(describeError(error), isNot(contains(token)));
    }
  });
}
