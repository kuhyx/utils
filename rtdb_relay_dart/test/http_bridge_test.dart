@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:test/test.dart';

import 'support/e2e_fixture.dart';
import 'support/live_rtdb.dart';
import 'support/loopback_server.dart';

final _now = DateTime.fromMillisecondsSinceEpoch(1800000000000);

Map<String, Object?> _body([
  String? path = '/api/jobs',
  Map<String, Object?> more = const {},
]) => {
  'method': 'GET',
  'path': path,
  'sent_at': _now.millisecondsSinceEpoch,
  ...more,
};

Matcher _refused(String code, {bool retry = false}) => throwsA(
  isA<RequestError>()
      .having((e) => e.code, 'code', code)
      .having((e) => e.retry, 'retry', retry),
);

Object? _unpack(Map<String, Object?> answer) => jsonDecode(
  utf8.decode(gzip.decode(base64.decode(answer['gz']! as String))),
);

void main() {
  late LoopbackServer server;
  final lines = <String>[];
  final bridges = <Bridge>[];

  Bridge bridge(
    BridgeTarget target, {
    Duration answerLimit = kAnswerLimit,
    int maxBytes = kMaxAnswerBytes,
    Sleep? sleep,
  }) {
    final made = Bridge(
      target,
      clock: () => _now,
      sleep: sleep ?? (_) => Future.delayed(const Duration(milliseconds: 5)),
      log: (level, message) => lines.add('$level $message'),
      answerLimit: answerLimit,
      maxBytes: maxBytes,
    );
    bridges.add(made);
    return made;
  }

  setUp(() async {
    server = await LoopbackServer.start();
    lines.clear();
  });
  tearDown(() async {
    for (final made in bridges) {
      made.close();
    }
    bridges.clear();
    await server.close();
  });

  group('forward', () {
    test('it sends the request and packs the answer', () async {
      final target = BridgeTarget(server.base, headers: {'x-pyg-phone': '1'});
      final out = await bridge(target).handle(
        _body('/api/jobs', {
          'method': 'POST',
          'query': {'since': 3, 'q': 'a b&c=ż'},
          'body': '{"a":"ż"}',
        }),
      );
      expect(out['status'], 200);
      expect(out['type'], 'application/json');
      expect(_unpack(out), {'ok': 1});
      final sent = server.seen.single;
      expect((sent.method, sent.path), ('POST', '/api/jobs'));
      expect(sent.query, {'since': '3', 'q': 'a b&c=ż'});
      expect(sent.headers.value('x-pyg-phone'), '1');
      expect(sent.headers.value('content-type'), 'application/json');
      expect(sent.body, '{"a":"ż"}');
    });

    test('an error and a redirect of the server are answers', () async {
      for (final status in [302, 404, 500]) {
        server.reply = (out) async {
          out
            ..statusCode = status
            ..headers.set('location', '${server.base}/other');
          await out.close();
        };
        final out = await bridge(BridgeTarget(server.base)).handle(_body());
        expect(out['status'], status);
      }
      expect(server.seen, hasLength(3));
    });
  });

  group('refuse', () {
    for (final (name, body) in [
      ('other prefix', _body('/other')),
      ('dots', _body('/api/../etc')),
      ('coded dots', _body('/api/%2e%2e/x')),
      ('second host', _body('//evil.example/api/')),
      ('user part', _body('@evil.example/api/')),
      ('line break', _body('/api/jobs\n')),
      ('query in the path', _body('/api/jobs?x=1')),
      ('method', _body('/api/jobs', {'method': 'DELETE'})),
      ('query text', _body('/api/jobs', {'query': 'x'})),
      ('body number', _body('/api/jobs', {'body': 3})),
      ('no path', _body(null)),
    ]) {
      test('the phone may not ask for this: $name', () async {
        await expectLater(
          bridge(BridgeTarget(server.base)).handle(body),
          _refused('forbidden'),
        );
        expect(server.seen, isEmpty);
      });
    }

    final now = _now.millisecondsSinceEpoch;
    for (final sent in [null, 'now', now - 121000, now + 121000]) {
      test('a request of another time: $sent', () async {
        await expectLater(
          bridge(BridgeTarget(server.base))
              .handle(_body('/api/jobs', {'sent_at': sent})),
          _refused('stale'),
        );
        expect(server.seen, isEmpty);
      });
    }

    for (final base in [
      'http://192.168.1.43:80',
      'https://127.0.0.1',
      'http://127.0.0.1:1/x',
      'http://127.0.0.1.evil.example',
      'http://127.0.0.1@evil.example',
    ]) {
      test('a server that is not on this PC: $base', () {
        expect(() => BridgeTarget(base), throwsFormatException);
      });
    }
  });

  group('start', () {
    test('a stopped server is started once for two callers', () async {
      final port = await freePort();
      final dir = await Directory.systemTemp.createTemp('bridge');
      addTearDown(() => dir.delete(recursive: true));
      final mark = File('${dir.path}/starts');
      LoopbackServer? late;
      addTearDown(() => late?.close());
      var waits = 0;
      final made = bridge(
        BridgeTarget(
          'http://127.0.0.1:$port',
          start: ['sh', '-c', 'echo x >> ${mark.path}'],
        ),
        sleep: (_) async {
          if (++waits == 3) late = await LoopbackServer.start(port);
          await Future<void>.delayed(const Duration(milliseconds: 5));
        },
      );
      final answers = await Future.wait([
        made.handle(_body()),
        made.handle(_body('/api/other')),
      ]);
      expect(answers.map((a) => a['status']), [200, 200]);
      await eventually(mark.existsSync);
      expect(mark.readAsStringSync(), 'x\n');
      expect(late!.seen, hasLength(2));
      expect(lines, ['INFO starting the server']);
    });

    for (final (start, retry) in [
      (<String>[], true),
      (['true'], true),
      (['/no/such/program'], false),
    ]) {
      test('a server that stays down is an error: $start', () async {
        final base = 'http://127.0.0.1:${await freePort()}';
        final made = bridge(
          BridgeTarget(base, start: start),
          sleep: (_) async {},
        );
        await expectLater(
          made.handle(_body()),
          _refused('server_down', retry: retry),
        );
        // The next caller is not stuck behind the failed one.
        await expectLater(
          made.handle(_body()),
          _refused('server_down', retry: retry),
        );
      });
    }
  });

  group('no whole answer', () {
    test('a broken one is not asked for again', () async {
      server.reply = (out) async =>
          (await out.detachSocket(writeHeaders: false)).destroy();
      await expectLater(
        bridge(BridgeTarget(server.base)).handle(_body()),
        _refused('broken'),
      );
      expect(server.seen, hasLength(1));
    });

    test('one that breaks in the middle', () async {
      server.reply = (out) async {
        out.contentLength = 100;
        final socket = await out.detachSocket();
        socket.write('half');
        await socket.flush();
        socket.destroy();
      };
      await expectLater(
        bridge(BridgeTarget(server.base)).handle(_body()),
        _refused('broken'),
      );
      expect(server.seen, hasLength(1));
    });

    test('a silent server is given up on', () async {
      server.reply = (_) => Completer<void>().future;
      const limit = Duration(milliseconds: 50);
      await expectLater(
        bridge(BridgeTarget(server.base), answerLimit: limit).handle(_body()),
        _refused('broken'),
      );
    });

    test('too big', () async {
      final target = BridgeTarget(server.base);
      await expectLater(
        bridge(target, maxBytes: 7).handle(_body()),
        _refused('too_big'),
      );
      expect(
        (await bridge(target, maxBytes: 8).handle(_body()))['status'],
        200,
      );
    });
  });

  group('command line', () {
    const base = 'http://127.0.0.1:47433';
    BridgeOptions parse(String more) => BridgeOptions.parse(
      '--app a --root a/v1 --base $base $more'.split(' '),
    );

    test('it gives the target', () {
      final options = parse('--header x-p:1 -- run --serve');
      final target = options.target;
      expect((options.app, options.root), ('a', 'a/v1'));
      expect((target.base, target.prefix), (base, '/api/'));
      expect(target.headers, {'x-p': '1'});
      expect(target.start, ['run', '--serve']);
      expect(() => parse('--header nope'), throwsFormatException);
      expect(() => BridgeOptions.parse(['--app', 'a']), throwsFormatException);
    });

    test('a secret header comes from a file', () async {
      final dir = await Directory.systemTemp.createTemp('bridge');
      addTearDown(() => dir.delete(recursive: true));
      final key = File('${dir.path}/key');
      final line = '--header-file x-key:${key.path}';
      // No key: not a bridge without the key.
      expect(() => parse(line), throwsFormatException);
      key.writeAsStringSync('\n');
      expect(() => parse(line), throwsFormatException);
      key.writeAsStringSync('ż');
      expect(() => parse(line), throwsFormatException);
      key.writeAsStringSync('0123abc\n');
      expect(parse(line).target.headers, {'x-key': '0123abc'});
      expect(() => parse('--header-file nope'), throwsFormatException);
    });
  });

  group('relay', () {
    test('the layout seals requests and results', () {
      final layout = bridgeLayout('pacmangui/v1');
      expect(layout.root, 'pacmangui/v1-e2e');
      E2eRuleKind kind(String leaf) =>
          layout.classify(['requests', testRid, leaf]).kind;
      expect([kind('req'), kind('result')], everyElement(E2eRuleKind.unit));
      expect(kind('claim'), E2eRuleKind.clear);
    });

    test('the phone gets its answer, an old request never runs', () async {
      final fake = await LiveRtdb.start();
      addTearDown(fake.close);
      const node = 'pacmangui/v1-e2e/requests';
      fake.write('$node/01J00000000000000000000001', {
        'req': {'kind': 'http'},
      });
      final endpoint = Endpoint(fake.url, () async => token);
      final serving = serveBridge(
        endpoint,
        'pw',
        'pacmangui/v1',
        bridge(BridgeTarget(server.base)),
        params: fastArgon,
        log: (level, message) => lines.add('$level $message'),
      );
      unawaited(serving.catchError((_) {}));
      await eventually(() => fake.listeners == 1);
      expect(lines, ['INFO connected']);
      expect(fake.at(node), isNull);

      final phone = endpoint.client(bridgeLayout('pacmangui/v1'));
      addTearDown(phone.close);
      final key = await unlockRelay(phone, 'pw', params: fastArgon);
      phone.sealer = RelaySealer(key.cipher(), layout: phone.layout);
      await phone.put('$node/$testRid/req', {
        'kind': 'http',
        'dev': 'd1',
        'created': 1,
        'body': _body(),
      });
      Object? result;
      await eventually(
        () async => (result = await phone.get('$node/$testRid/result')) != null,
      );
      final answer = result! as Map<String, Object?>;
      expect((answer['ok'], answer['status']), (true, 200));
      expect(_unpack(answer), {'ok': 1});
      // Nothing readable on the server.
      expect(jsonEncode(fake.at(node)), isNot(contains('/api/jobs')));

      // Not sealed: it never reaches the server on the PC.
      const other = '01J00000000000000000000002';
      await phone.raw().put('$node/$other/req', {
        'kind': 'http',
        'body': _body(),
      });
      await eventually(
        () async => (result = await phone.get('$node/$other/result')) != null,
      );
      expect((result! as Map)['code'], 'unsealed');
      expect(server.seen, hasLength(1));
      fake.send('cancel');
      await expectLater(serving, throwsA(isA<RtdbError>()));
    });
  });
}
