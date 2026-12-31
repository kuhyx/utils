@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:test/test.dart';

const _config = FirebaseConfig(
  apiKey: 'k',
  databaseUrl: 'https://db.example',
  projectId: 'p',
  uid: 'u',
  email: 'e',
);

FirebaseCredentialStore _session() => InMemoryCredentialStore(
  FirebaseCredentials(
    idToken: 'old',
    refreshToken: 'r1',
    expiresAt: DateTime.utc(2020),
  ),
);

Matcher _setup(String why) => throwsA(
  isA<SetupError>().having((e) => e.message, 'message', contains(why)),
);

void main() {
  test('it gives a fresh token of the stored session', () async {
    final seen = <http.Request>[];
    final endpoint = await connect(
      'app',
      config: _config,
      store: _session(),
      newHttp: () => MockClient((request) async {
        seen.add(request);
        return http.Response(
          jsonEncode({
            'id_token': 'new',
            'refresh_token': 'r2',
            'expires_in': '3600',
          }),
          200,
        );
      }),
    );
    expect(endpoint.url, 'https://db.example');
    expect(seen, isEmpty);
    expect(await endpoint.idToken(), 'new');
    expect(await endpoint.idToken(), 'new');
    expect(seen, hasLength(1));
  });

  test('a refused session is a relay error', () async {
    final endpoint = await connect(
      'app',
      config: _config,
      store: _session(),
      newHttp: () => MockClient(
        (_) async => http.Response('{"error":{"message":"REVOKED"}}', 400),
      ),
    );
    await expectLater(
      endpoint.idToken(),
      throwsA(
        isA<RtdbError>().having(
          (e) => e.message,
          'message',
          startsWith('the sign-in failed: '),
        ),
      ),
    );
  });

  test(
    'without a session it says what to run',
    () => expectLater(
      connect('app', config: _config, store: InMemoryCredentialStore()),
      _setup('~/.config/app'),
    ),
  );

  test('a client sends nothing before it can seal', () async {
    final layout = bridgeLayout('a/v1');
    final db = Endpoint(
      'https://db.example',
      () async => 't',
      newHttp: () => MockClient((_) async => fail('sent')),
    ).client(layout);
    await expectLater(
      db.put('${layout.root}/requests/01J0000000000000000000000R/req', {
        'a': 1,
      }),
      throwsA(isNot(isA<TestFailure>())),
    );
  });

  test('the passphrase comes from a file, never empty', () async {
    final dir = await Directory.systemTemp.createTemp('signin');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/password');
    await expectLater(readPassphrase(file: file), _setup('No such file'));
    await file.writeAsString(' \n');
    await expectLater(readPassphrase(file: file), _setup('empty'));
    await file.writeAsString('zażółć \n');
    expect(await readPassphrase(file: file), 'zażółć');
  });
}
