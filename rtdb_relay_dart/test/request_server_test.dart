@TestOn('vm')
library;

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:test/test.dart';

import 'support/e2e_fixture.dart';
import 'support/live_rtdb.dart';

const requests = 'tutor/v1-e2e/requests';
const node = '$requests/$testRid';

Map<String, Object?> _req(String kind, [Object? body]) => {
  'kind': kind,
  'dev': 'd1',
  'created': 1,
  'sent_at': 1,
  'body': body,
};

void main() {
  late LiveRtdb fake;
  late RtdbClient db;
  final lines = <String>[];
  var ran = 0;

  RequestServer server(
    Map<String, RequestHandler> handlers, {
    Duration renewEvery = kRenew,
  }) => RequestServer(
    db,
    'pc',
    handlers,
    log: (level, message) => lines.add('$level $message'),
    renewEvery: renewEvery,
    sleep: (_) => Future.delayed(const Duration(milliseconds: 5)),
  );

  final handlers = <String, RequestHandler>{
    'echo': (body) async {
      ran++;
      return {'echo': body['x']};
    },
    'refuse': (_) async =>
        throw const RequestError('not_now', 'cannot start', retry: true),
    'bug': (_) async =>
        throw http.ClientException('gone', Uri.parse('http://x/?auth=$token')),
  };

  Future<Map<String, Object?>?> answer([String rid = testRid]) async {
    final raw = await db.raw().get(node);
    return await server(handlers)
        .answer(rid, raw as Map<String, Object?>? ?? {});
  }

  Future<Map<Object?, Object?>?> result() async =>
      await db.get('$node/result') as Map?;

  setUp(() async {
    ran = 0;
    lines.clear();
    fake = await LiveRtdb.start();
    db = fake.tutorClient();
  });
  tearDown(() async {
    db.close();
    await fake.close();
    expect(lines.join('\n'), isNot(contains(token)));
  });

  for (final (kind, body, want) in [
    ('echo', {'x': 7}, {'ok': true, 'kind': 'echo', 'echo': 7}),
    ('echo', 'not a map', {'ok': true, 'kind': 'echo'}),
    ('nope', null, {'ok': false, 'kind': 'nope', 'code': 'unknown_kind'}),
    ('refuse', null, {'ok': false, 'code': 'not_now', 'retry': true}),
    ('bug', null, {'code': 'internal', 'error': 'ClientException'}),
  ]) {
    test('$kind with $body gives $want', () async {
      await db.put('$node/req', _req(kind, body));
      expect(await answer(), isNotNull);
      final got = (await result())!;
      for (final MapEntry(:key, :value) in want.entries) {
        expect(got[key], value, reason: key);
      }
      expect(got['at'], fake.serverTime);
      expect(fake.at('$node/claim/attempt'), 1);
      expect(await answer(), isNull, reason: 'it has a result');
    });
  }

  test('a subclass sees the request and the written result', () async {
    await db.put('$node/req', _req('echo', {'x': 7}));
    final raw = await db.raw().get(node);
    final server = _Marked(db, 'pc', handlers);
    await server.answer(testRid, raw! as Map<String, Object?>);
    final got = (await result())!;
    expect(got['echo'], '$testRid 1 7');
    expect(got['status'], 'logged');
    expect(server.written, [testRid]);
  });

  test('a plaintext request and one with another key do not run', () async {
    for (final bad in [
      _req('echo', {'x': 1}),
      {'_e2e': 'AQ==', 'created': 1},
    ]) {
      fake.write(node, {'req': bad});
      await answer();
      expect((await result())!['code'], 'unsealed');
    }
    expect(ran, 0);
  });

  test('it skips a bad id, a node without req and a held lease', () async {
    await db.put('$node/req', _req('echo'));
    expect(await answer('not-a-ulid'), isNull);
    fake.write('$node/claim', {'by': 'o', 'lease_until': 9000000000000000});
    expect(await answer(), isNull);
    fake.write('$node/req', null);
    expect(await answer(), isNull);
    expect(ran, 0);
  });

  test('run serves a new request once and renews its lease', () async {
    final phases = <Object?>[];
    final relay = server(renewEvery: const Duration(milliseconds: 10), {
      'slow': (_) async {
        ran++;
        await eventually(() => fake.at('$node/claim/phase') == 'running');
        phases.add(fake.at('$node/claim/phase'));
        return {};
      },
    });
    final run = relay.run();
    await eventually(() => fake.listeners == 1);
    await db.put('$node/req', _req('slow'));
    await eventually(() => fake.at('$node/result') != null);
    await relay.stop();
    await run;
    expect(phases, ['running']);
    expect(ran, 1);
  });

  test('an event before the result arrives does not run it again', () async {
    await db.put('$node/req', _req('echo', {'x': 1}));
    final relay = server(handlers);
    final tree = {testRid: await db.raw().get(node)};
    relay.dispatch(tree);
    await Future.wait(relay.running);
    relay.dispatch(tree);
    expect(relay.running, isEmpty);
    expect(ran, 1);
  });

  test('a result that could not be written is written later', () async {
    await db.put('$node/req', _req('echo', {'x': 1}));
    fake.broken.add('PUT $node/result');
    final relay = server(handlers);
    final tree = {testRid: await db.raw().get(node)};
    relay.dispatch(tree);
    await Future.wait(relay.running);
    expect(lines.single, startsWith('ERROR request $testRid failed'));
    fake.broken.clear();
    relay.dispatch(tree);
    await Future.wait(relay.running);
    expect((await result())!['echo'], 1);
    expect(ran, 1);
  });

  test('dispatch starts a request once and skips the rest', () async {
    final gate = Completer<Map<String, Object?>>();
    final relay = server({'wait': (_) => gate.future});
    await db.put('$node/req', _req('wait'));
    final tree = {
      testRid: await db.raw().get(node),
      'x': 'flat',
      'y': {'result': <String, Object?>{}},
    };
    relay
      ..dispatch(tree)
      ..dispatch(tree);
    expect(relay.running, hasLength(1));
    gate.complete({});
    await Future.wait(relay.running);
  });

  test('it comes back after a drop, and ends when the rules refuse', () async {
    final relay = server(handlers);
    final run = relay.run();
    await eventually(() => fake.listeners == 1);
    fake.send('auth_revoked');
    await eventually(
      () => fake.log.where((l) => l == 'GET $requests').length == 2,
    );
    await db.put('$node/req', _req('echo'));
    await eventually(() => fake.at('$node/result') != null);
    fake.send('cancel');
    await expectLater(run, throwsA(isA<RtdbError>()));
  });
}

class _Marked extends RequestServer {
  new(super.db, super.worker, super.handlers);

  final List<String> written = [];

  @override
  Map<String, Object?> bodyFor(String rid, Map<String, Object?> req) => {
    'x': '$rid ${req['created']} ${super.bodyFor(rid, req)['x']}',
  };

  @override
  Map<String, Object?> resultFor(String rid, Map<String, Object?> result) => {
    ...result,
    'status': 'logged',
  };

  @override
  Future<void> onWritten(String rid, Map<String, Object?> result) async =>
      written.add(rid);
}
