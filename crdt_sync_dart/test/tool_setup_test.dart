/// The setup tools: sign-in, checks, the Desktop client and the cleanup.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import '../tool/e2e_cleanup.dart' as cleanup;
import '../tool/google_id_token.dart' as id_token;
import '../tool/link_google.dart' as link;
import '../tool/preflight_firebase.dart' as preflight;
import '../tool/refresh_oauth_secret.dart' as refresh;
import '../tool/register_desktop_client.dart' as register;
import '../tool/seed_session.dart' as seed;
import '../tool/src/client_probe.dart';
import '../tool/src/desktop_client.dart';
import '../tool/src/oauth.dart';
import '../tool/src/seeded_apps.dart';
import '../tool/src/tool_env.dart';
import '../tool/verify_desktop_client.dart' as verify;
import 'e2e_fakes.dart';

String _jwt(Map<String, Object> claims) =>
    'h.${base64Url.encode(utf8.encode(jsonEncode(claims))).replaceAll('=', '')}'
    '.s';

final _google = _jwt({
  'iss': 'https://accounts.google.com',
  'email': 'e@x',
  'aud': 'web',
});

String _clientJson({String? secret = 's', String project = projectId}) =>
    jsonEncode({
      'installed': {
        'client_id': 'd.apps.googleusercontent.com',
        'project_id': project,
        'client_secret': ?secret,
        'redirect_uris': ['http://localhost'],
      },
    });

void main() {
  late Directory home;
  late List<String> said;
  late List<http.Request> sent;

  /// What the servers answer; a test changes it.
  late String uid;
  late int readStatus;
  late String tokenError;

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  Future<http.Response> answer(http.Request request) async {
    sent.add(request);
    final url = request.url;
    if (url.host == 'identitytoolkit.googleapis.com') {
      return json({
        'idToken': _jwt({'user_id': uid}),
        'refreshToken': 'r${sent.length}',
        'expiresIn': '3600',
        'localId': uid,
        'email': 'e@x',
      });
    }
    if ('$url' == tokenEndpoint) {
      if (request.bodyFields['code'] == 'good') {
        return json({'id_token': _google});
      }
      return json({'error': tokenError, 'error_description': 'd'}, 400);
    }
    if (url.host == 'accounts.google.com') return http.Response('', 302);
    final signedIn = url.queryParameters.containsKey('auth');
    return json({}, signedIn ? readStatus : 401);
  }

  /// A browser that consents at once, after asking for the icon.
  Future<bool> consent(String url) async {
    final query = Uri.parse(url).queryParameters;
    final back = Uri.parse(query['redirect_uri'] ?? 'http://none');
    if (back.host == 'none') return true;
    expect((await http.get(back.resolve('/favicon.ico'))).statusCode, 204);
    final done = await http.get(
      back.replace(queryParameters: {'code': 'good', 'state': query['state']}),
    );
    expect(done.statusCode, 200);
    return true;
  }

  ToolEnv env({Future<bool> Function(String url)? open}) => ToolEnv(
    client: MockClient(answer),
    home: home.path,
    say: said.add,
    open: open ?? consent,
    sleep: (_) async {},
  );

  String all() => said.join('\n');

  setUp(() {
    home = Directory.systemTemp.createTempSync('crdt_tool');
    said = [];
    sent = [];
    uid = 'u';
    readStatus = 200;
    tokenError = 'invalid_grant';
    env().firebaseFile
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '{"apiKey": "AIzaK", "databaseUrl": "https://db", "projectId": "p", '
        '"uid": "u", "email": "e@x"}',
      );
    env().passwordFile.writeAsStringSync('pw');
  });
  tearDown(() => home.deleteSync(recursive: true));

  const web = ['--client-id=w', '--client-secret=s', '--port=0'];

  test('the app list is that of the Python tool', () async {
    final result = await Process.run('python3', [
      '-c',
      'from tool._seeded_apps import *; print(*DEFAULT_APPS)',
    ], workingDirectory: '../crdt-sync');
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect((result.stdout as String).trim().split(' '), defaultApps);
  });

  test('one consent seeds and proves each app', () async {
    final args = [...web, '--app=todo', '--app=tutor'];
    expect(await seed.run(args, env()), 0, reason: all());
    final one = (await env().storeFor('todo').load())!.refreshToken;
    final two = (await env().storeFor('tutor').load())!.refreshToken;
    expect(one, isNot(two));
    expect(sent.where((r) => '${r.url}' == tokenEndpoint), hasLength(1));
    expect(sent.where((r) => r.url.host == 'db'), hasLength(2));
  });

  test('a session that cannot read, or another uid, fails the seed', () async {
    final args = [...web, '--app=todo'];
    readStatus = 401;
    expect(await seed.run(args, env()), 1);
    expect(all(), contains('cannot read the database'));
    expect(said.last, '  ..  rerun with: --app todo');
    await env().storeFor('todo').clear();
    uid = 'other';
    expect(await seed.run(args, env()), 1);
    expect(await env().storeFor('todo').load(), isNull);
  });

  test('wrong arguments give code 2 and send nothing', () async {
    expect(await seed.run(['--client-id=w'], env()), 2);
    expect(await seed.run([...web, '--app=diet-guard'], env()), 2);
    expect(await link.run([], env()), 2);
    expect(await seed.run(['--help'], env()), 0);
    expect(sent, isEmpty);
  });

  test('the token goes to a private file', () async {
    final file = File('${home.path}/token');
    expect(await id_token.run([...web, '--output=${file.path}'], env()), 0);
    expect(file.readAsStringSync(), _google);
    expect(file.statSync().modeString(), 'rw-------');
  });

  test('silence, a refusal and a wrong state end the consent', () async {
    Future<String> flow(Map<String, String> back) => fetchIdToken(
      env(
        open: (url) async {
          final to = Uri.parse(url).queryParameters['redirect_uri']!;
          if (back.isNotEmpty) {
            await http.get(Uri.parse(to).replace(queryParameters: back));
          }
          return true;
        },
      ),
      const OAuthClient('w', 's'),
      timeout: const Duration(milliseconds: 300),
    );
    Matcher says(String text) => throwsA(
      isA<ToolError>().having((e) => e.message, 'message', contains(text)),
    );
    await expectLater(flow({}), says('no response'));
    await expectLater(flow({'error': 'denied'}), says('refused: denied'));
    await expectLater(flow({'code': 'good', 'state': 'x'}), says('state'));
  });

  test('a link sends the old session and must keep the uid', () async {
    final args = ['--google-id-token', '$_google\n'];
    expect(await link.run(args, env()), 0, reason: all());
    expect(jsonDecode(sent.last.body), containsPair('idToken', isNotEmpty));
    uid = 'other';
    expect(await link.run(args, env()), 1);
    expect(all(), contains('LINKED THE WRONG ACCOUNT'));
    expect(() => link.describeGoogleToken('a.b'), throwsA(isA<ToolError>()));
    expect(
      () => link.describeGoogleToken(_jwt({'iss': 'evil'})),
      throwsA(isA<ToolError>()),
    );
  });

  test('the preflight stops at the first fault', () async {
    expect(await preflight.run([], env()), 0, reason: all());
    uid = 'other';
    expect(await preflight.run([], env()), 1);
    expect(said.last, contains('the rules pin'));
    sent.clear();
    env().passwordFile.writeAsStringSync('pw\n');
    expect(await preflight.run([], env()), 1);
    expect(said.last, contains('whitespace'));
    expect(sent, isEmpty);
  });

  test('only a Desktop client of this project is accepted', () {
    expect(parseClientJson(_clientJson()).secret, 's');
    for (final bad in [
      'x',
      '[]',
      '{"web": {}}',
      _clientJson(secret: null),
      _clientJson(project: 'other'),
    ]) {
      expect(() => parseClientJson(bad), throwsA(isA<ToolError>()));
    }
  });

  test('the download is picked up, stored and verified', () async {
    final downloads = Directory('${home.path}/Downloads')..createSync();
    File file(String name, String text) =>
        File('${downloads.path}/$name')..writeAsStringSync(text);
    file('client_secret_a.json', _clientJson(secret: null));
    final good = file('client_secret_d.json', _clientJson());
    final past = DateTime.now().subtract(const Duration(minutes: 1));
    await register.pickUp(env(), downloads, past);
    expect(good.existsSync(), isFalse);
    expect(clientFile(env()).statSync().modeString(), 'rw-------');
    expect(await verify.run([], env()), 0, reason: all());
    tokenError = 'invalid_client';
    expect(await verify.run(['--probe-only'], env()), 1);
    expect(said.last, contains('the stored secret is wrong'));
    await expectLater(
      register.pickUp(env(), downloads, DateTime.now(), wait: Duration.zero),
      throwsA(isA<ToolError>()),
    );
  });

  test('a refused redirect is told in words', () {
    final raw = base64Url.encode(utf8.encode('\x01redirect_uri_mismatch\x02'));
    final got = classifyAuthLocation('https://x/?authError=$raw&a=b');
    expect(got.ok, isFalse);
    expect(got.detail, endsWith(': redirect_uri_mismatch'));
    expect(classifyAuthLocation(null).ok, isTrue);
  });

  test('a bad secret is not stored', () async {
    final file = env().config('crdt-sync/oauth_client_secret');
    Future<int> run(String secret) => refresh.run(
      ['--app=todo'],
      env(open: (_) async => false),
      readSecret: (_) async => secret,
    );
    expect(await run('nope'), 1);
    expect(file.existsSync(), isFalse);
  });

  test('a cleanup without an encrypted copy is refused', () async {
    final store = MemoryRemote();
    Future<int> run() =>
        cleanup.cleanUp(env(), store, 'app/notes', 'pw', apply: true);
    expect(await run(), 1);
    expect(said.last, startsWith('refused: no e2e header'));
  });
}
