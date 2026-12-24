import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:relay_http_flutter/relay_http_flutter.dart';
import 'package:rtdb_relay/rtdb_relay.dart';

/// The database in memory; [pc] plays the PC after each request.
class FakeDb {
  Object? tree;
  bool offline = false;
  final log = <String>[];
  void Function(String node, Map<String, dynamic> body)? pc;
  final _open = <(String, StreamController<List<int>>)>[];

  late final client = RtdbClient(
    layout: relayHttpLayout('demo/v1'),
    databaseUrl: 'https://fake',
    idToken: () async => 'token',
    httpClient: MockClient.streaming(_handle),
    namespace: '',
    retryWaits: const [],
  );

  void write(String path, Object? value) {
    tree = setAt(tree, path, value);
    for (final (at, out) in [..._open]) {
      if (!'$path/'.startsWith('$at/')) continue;
      _send(out, path.substring(at.length), value);
    }
  }

  void _send(StreamController<List<int>> out, String path, Object? data) =>
      out.add(
        utf8.encode(
          'event: put\ndata: ${jsonEncode({'path': path, 'data': data})}\n\n',
        ),
      );

  Future<http.StreamedResponse> _handle(
    http.BaseRequest request,
    http.ByteStream body,
  ) async {
    final path = request.url.path.substring(1).replaceFirst('.json', '');
    final streams = request.headers['Accept'] == 'text/event-stream';
    log.add('${streams ? 'LISTEN' : request.method} $path');
    if (offline) throw http.ClientException('offline');
    if (streams) {
      late final StreamController<List<int>> out;
      out = StreamController(
        onListen: () => _send(out, '/', getAt(tree, path)),
        onCancel: () => _open.removeWhere((entry) => entry.$2 == out),
      );
      _open.add((path, out));
      return http.StreamedResponse(out.stream, 200);
    }
    Object? answer;
    if (request.method == 'PUT') {
      answer = jsonDecode(await body.bytesToString());
      write(path, answer);
      final req = answer! as Map<String, dynamic>;
      final node = path.substring(0, path.length - '/req'.length);
      pc?.call(node, req['body'] as Map<String, dynamic>);
    } else {
      write(path, null);
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(answer))),
      200,
    );
  }

  void answer(String node, Object json, {int status = 200}) =>
      write('$node/result', {
        'ok': true,
        'kind': 'http',
        'status': status,
        'type': 'application/json; charset=utf-8',
        'gz': base64Encode(gzip.encode(utf8.encode(jsonEncode(json)))),
      });
}

void main() {
  late FakeDb db;
  late RelayHttpClient phone;
  setUp(() {
    db = FakeDb();
    phone = RelayHttpClient(
      client: db.client,
      claimWait: const Duration(milliseconds: 100),
      answerWait: const Duration(milliseconds: 100),
    );
  });
  tearDown(() => phone.close());

  test('a request goes out whole and its answer comes back', () async {
    late Map<String, dynamic> seen;
    db.pc = (node, body) {
      seen = body;
      db.answer(node, {'name': 'żółw'}, status: 201);
    };
    final answer = await phone.post(
      Uri.parse('http://pc/api/jobs?since=3'),
      body: '{"a":1}',
    );
    expect(answer.statusCode, 201);
    expect(jsonDecode(answer.body), {'name': 'żółw'});
    expect(seen, containsPair('method', 'POST'));
    expect(seen, containsPair('path', '/api/jobs'));
    expect(seen, containsPair('query', {'since': '3'}));
    expect(seen, containsPair('body', '{"a":1}'));
    expect(phone.reachable.value, isTrue);
    await pumpEventQueue();
    expect(db.log.last, startsWith('DELETE demo/v1-e2e/requests/'));
  });

  test('later requests use the connection that is open', () async {
    db.pc = (node, _) => db.answer(node, 1);
    for (var i = 0; i < 3; i++) {
      await phone.get(Uri.parse('/api/x'));
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(db.log.where((line) => line.startsWith('LISTEN')), hasLength(1));
  });

  Future<PcException> failure() async {
    try {
      await phone.get(Uri.parse('/api/x'));
    } on PcException catch (error) {
      return error;
    }
    fail('no error');
  }

  test('a PC that is off: the request is taken back', () async {
    final error = await failure();
    expect(error.mayHaveRun, isFalse);
    expect('$error', contains('may be off'));
    expect(phone.reachable.value, isFalse);
    await pumpEventQueue();
    expect(getAt(db.tree, 'demo/v1-e2e/requests'), anyOf(isNull, isEmpty));
  });

  test('a PC that took it but says nothing may have done it', () async {
    db.pc = (node, _) => db.write('$node/claim', {'by': 'pc'});
    expect((await failure()).mayHaveRun, isTrue);
  });

  test('a refusal says why', () async {
    db.pc = (node, _) => db.write('$node/result', {
      'ok': false,
      'code': 'forbidden',
      'error': 'the phone may not ask for this',
    });
    final error = await failure();
    expect('$error', 'The PC says: the phone may not ask for this.');
    expect(error.mayHaveRun, isFalse);
  });

  test('no connection', () async {
    db.offline = true;
    expect('${await failure()}', 'No connection to the PC.');
  });

  test('without the passphrase nothing leaves the phone', () async {
    final sent = <String>[];
    final locked = RelayHttpClient(
      client: RtdbClient(
        layout: relayHttpLayout('demo/v1'),
        databaseUrl: 'https://fake',
        idToken: () async => 'token',
        httpClient: MockClient((request) async {
          sent.add(request.method);
          return http.Response('null', 200);
        }),
        namespace: '',
        sealRequired: true,
      ),
      claimWait: const Duration(milliseconds: 50),
    );
    await expectLater(
      locked.get(Uri.parse('/api/x')),
      throwsA(isA<PcException>()),
    );
    locked.close();
    expect(sent, isNot(contains('PUT')));
  });
}
