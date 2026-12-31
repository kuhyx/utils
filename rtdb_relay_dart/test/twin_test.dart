@TestOn('linux')
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:test/test.dart';

import 'support/loopback_server.dart';

/// The Python of the live bridges: the system one has no httpx.
final _python = File(
  '${Platform.environment['HOME']}'
  '/.local/share/rtdb-http-bridge/venv/bin/python',
);

/// What the server saw, without the headers that only name the client.
List<Object?> _view(Seen seen) => [
  seen.method,
  seen.path,
  seen.query,
  seen.body,
  for (final name in ['content-type', 'x-key']) seen.headers.value(name),
];

/// An answer with its bytes unpacked: the two gzip headers differ.
Map<String, Object?> _open(Map<String, Object?> answer) => {
  ...answer,
  if (answer['gz'] case final String gz) 'gz': gzip.decode(base64.decode(gz)),
};

void main() {
  test(
    'the bridge answers as the Python one does',
    skip: _python.existsSync() ? null : '${_python.path} is not installed',
    () async {
      final twin = File('test/twin_driver.py').absolute;
      final root = twin.parent.parent.parent.path;
      final process = await Process.start(
        _python.path,
        [twin.path],
        environment: {'PYTHONPATH': '$root/rtdb_relay:$root/crdt-sync'},
      );
      addTearDown(process.kill);
      final errors = process.stderr.transform(utf8.decoder).join();
      final answers = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      Future<Map<String, Object?>> python(Map<String, Object?> ask) async {
        process.stdin.writeln(jsonEncode(ask));
        if (!await answers.moveNext()) fail(await errors);
        return jsonDecode(answers.current) as Map<String, Object?>;
      }

      final server = await LoopbackServer.start();
      addTearDown(server.close);
      final random = Random(656);
      T pick<T>(List<T> from) => from[random.nextInt(from.length)];
      const now = 1800000000000;
      final codes = <Object?, int>{};

      for (var i = 0; i < 1500; i++) {
        final ask = {
          'base': server.base,
          'prefix': pick(['/api/', '/api/', '/', '/api/jobs']),
          'headers': pick([
            <String, String>{},
            {'x-key': '0123abc'},
          ]),
          'now': now,
          'body': <String, Object?>{
            'method': random.nextInt(9) == 0
                ? pick(['PUT', 'get', null])
                : pick(['GET', 'POST']),
            'path': random.nextInt(12) == 0
                ? pick(['', '/', 'api/x', '//api/x', '/api/x/', '/ą', null, 5])
                : [
                    pick(['/api', '/api', '/api', '/api', '/api', '/other']),
                    for (var n = random.nextInt(4); n > 0; n--)
                      pick([
                        '/jobs',
                        '/a.b-c~d',
                        '/x@y:1+2',
                        '/...',
                        '/.x',
                        if (random.nextInt(12) == 0) ...[
                          '/..',
                          '/.',
                          '//',
                          '/%2e',
                          '/a b',
                          '/a?b=1',
                          '/a#b',
                          '/a\n',
                        ],
                      ]),
                  ].join(),
            if (random.nextBool())
              'query': random.nextInt(9) == 0
                  ? pick([
                      'x',
                      3,
                      [1],
                      null,
                    ])
                  : {
                      for (var n = random.nextInt(4); n > 0; n--)
                        pick(['q', 'since', 'a b', 'ż&=']): pick<Object>([
                          3,
                          -1.5,
                          '',
                          'a b+c',
                          '100%&x=y#z',
                          'zażółć/?',
                          '😀',
                        ]),
                    },
            if (random.nextBool())
              'body': random.nextInt(9) == 0
                  ? pick([3, true])
                  : pick([null, '', '{"a":1}', 'zażółć\n']),
            if (random.nextInt(15) > 0)
              'sent_at': random.nextInt(9) == 0
                  ? pick(['now', null, true, now - 120001, now + 120001])
                  : pick([now, now - 120000, now + 120000, now - 0.5]),
          },
        };
        final status = pick([200, 200, 201, 302, 404, 500]);
        final type = pick([null, 'application/json', 'text/plain; charset=x']);
        final bytes = [
          for (var n = random.nextInt(3) * 40; n > 0; n--) random.nextInt(256),
        ];
        final packed = random.nextInt(4) == 0;
        server.reply = (out) async {
          out
            ..statusCode = status
            ..headers.removeAll('content-type');
          if (type != null) out.headers.set('content-type', type);
          if (packed) out.headers.set('content-encoding', 'gzip');
          out.add(packed ? gzip.encode(bytes) : bytes);
          await out.close();
        };

        final wanted = _open(await python(ask));
        final wantedSeen = server.seen.map(_view).toList();
        server.seen.clear();

        final bridge = Bridge(
          BridgeTarget(
            server.base,
            prefix: ask['prefix']! as String,
            headers: ask['headers']! as Map<String, String>,
          ),
          clock: () => DateTime.fromMillisecondsSinceEpoch(now),
        );
        Map<String, Object?> got;
        try {
          got = _open(
            await bridge.handle(ask['body']! as Map<String, Object?>),
          );
        } on RequestError catch (e) {
          got = {'code': e.code, 'error': e.message, 'retry': e.retry};
        }
        bridge.close();
        final gotSeen = server.seen.map(_view).toList();
        server.seen.clear();
        expect(got, wanted, reason: '$i: $ask');
        expect(gotSeen, wantedSeen, reason: '$i: $ask');
        codes.update(got['code'] ?? 'ok', (n) => n + 1, ifAbsent: () => 1);
      }
      printOnFailure('$codes');
      expect(codes['ok'], greaterThan(400));
      expect(codes['forbidden'], greaterThan(50));
      expect(codes['stale'], greaterThan(20));

      final key = File(
        '${(await Directory.systemTemp.createTemp('twin')).path}/key',
      )..writeAsStringSync(' 0123abc\n');
      addTearDown(() => key.parent.delete(recursive: true));
      final refused = <bool>[];
      for (var i = 0; i < 300; i++) {
        final argv = [
          for (final part in [
            if (random.nextInt(12) > 0) ['--app', 'a'],
            if (random.nextInt(12) > 0) ['--root', 'a/v1'],
            if (random.nextInt(12) > 0)
              [
                '--base',
                pick([
                  'http://127.0.0.1:47433',
                  'http://localhost:1',
                  'http://[::1]:80',
                  'http://127.0.0.1',
                  if (random.nextInt(3) == 0) ...[
                    'http://10.0.0.1:1',
                    'https://127.0.0.1:1',
                    'http://127.0.0.1:1/',
                    'localhost:1',
                  ],
                ]),
              ],
            if (random.nextInt(3) == 0) ['--prefix=/x/'],
            for (var n = random.nextInt(3); n > 0; n--)
              [
                '--header',
                pick(['x-a:1', 'x-b: 2, 3 ', 'x-a:c:d', 'x-e:', 'nope', ':1']),
              ],
            if (random.nextInt(3) == 0)
              [
                '--header-file',
                pick(['x-k:${key.path}', 'x-a:${key.path}', 'x-k:/no', 'x-k:']),
              ],
            if (random.nextInt(20) == 0) ['--what'],
          ]..shuffle(random))
            ...part,
          if (random.nextBool())
            ...pick([
              ['--', 'run', '--serve'],
              ['--', 'run', '--app', 'b', '-h'],
              ['--'],
              ['run'],
            ]),
        ];
        Map<String, Object?> got;
        try {
          final options = BridgeOptions.parse(argv);
          got = {
            'app': options.app,
            'root': options.root,
            'base': options.target.base,
            'prefix': options.target.prefix,
            'headers': options.target.headers,
            'start': options.target.start,
          };
        } on FormatException {
          got = {'refused': true};
        }
        expect(got, await python({'argv': argv}), reason: '$argv');
        refused.add(got.containsKey('refused'));
      }
      expect(refused.toSet(), {true, false});
      await process.stdin.close();
      expect(await errors, isEmpty);
    },
  );
}
