/// The headless HTTP client: what it repeats and how it fails.
library;

import 'dart:async';
import 'dart:io';

import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

final _url = Uri.parse('https://db/x.json');

void main() {
  late List<Duration> slept;
  late List<String> sent;

  http.Client client(
    Future<http.Response> Function(int attempt) answer, {
    Duration timeout = const Duration(seconds: 15),
  }) => syncHttpClient(
    timeout: timeout,
    inner: MockClient((request) {
      sent.add('${request.method} ${request.headers['a']}');
      return answer(sent.length);
    }),
    sleep: (delay) async => slept.add(delay),
  );

  setUp(() {
    slept = [];
    sent = [];
  });

  test('a GET is repeated after a bad status or a lost network', () async {
    final http.Response got = await client((attempt) async {
      if (attempt == 1) throw http.ClientException('gone');
      return http.Response('n$attempt', attempt == 2 ? 503 : 200);
    }).get(_url, headers: {'a': 'b'});
    expect(got.body, 'n3');
    expect(sent, ['GET b', 'GET b', 'GET b']);
    expect(slept, [Duration.zero, const Duration(milliseconds: 600)]);
  });

  test('the fourth failure is the answer', () async {
    final got = await client(
      (attempt) async => http.Response('n$attempt', 500),
    ).get(_url);
    expect((got.statusCode, got.body), (500, 'n4'));
    expect(slept, hasLength(3));
  });

  test('a write and a refused GET go out once', () async {
    await client((_) async => http.Response('', 503)).put(_url, body: 'x');
    expect(sent, hasLength(1));
    await client((_) async => http.Response('', 401)).get(_url);
    expect(sent, hasLength(2));
  });

  test('silence and a TLS failure count as no network', () async {
    final lost = throwsA(isA<http.ClientException>());
    final silent = client(
      (_) => Completer<http.Response>().future,
      timeout: const Duration(milliseconds: 5),
    );
    await expectLater(silent.put(_url), lost);
    await expectLater(
      client((_) => throw const HandshakeException('bad')).put(_url),
      lost,
    );
  });

  test('a body that stops halfway counts as no network', () async {
    final stuck = syncHttpClient(
      timeout: const Duration(milliseconds: 5),
      inner: MockClient.streaming(
        (_, _) async =>
            http.StreamedResponse(StreamController<List<int>>().stream, 200),
      ),
    );
    await expectLater(stuck.get(_url), throwsA(isA<http.ClientException>()));
  });
}
