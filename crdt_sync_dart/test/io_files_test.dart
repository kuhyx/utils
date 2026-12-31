/// The files a headless program keeps, alone and next to the Python twin.
@TestOn('linux')
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:test/test.dart';

import 'e2e_fakes.dart';

const _config =
    '{"_comment_x": "PASTE_", "apiKey": "k", "databaseUrl": "https://db", '
    '"projectId": "p", "uid": "u", "email": "e@x"}';

FirebaseCredentials _session(String refresh) => FirebaseCredentials(
  idToken: 'id',
  refreshToken: refresh,
  expiresAt: DateTime.utc(2026, 12, 31, 10, 0, 0, 0, 5),
);

void main() {
  late Directory dir;
  File at(String name) => File('${dir.path}/$name');
  String mode(File file) => file.statSync().modeString();
  Matcher config(String text) => throwsA(
    isA<ConfigException>().having((e) => e.message, 'message', contains(text)),
  );

  setUp(() => dir = Directory.systemTemp.createTempSync('crdt_io'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('the config names the file and every bad field', () async {
    final file = at('firebase.json');
    await expectLater(
      loadFirebaseConfig(file: file),
      config('${file.path} does not exist'),
    );
    file.writeAsStringSync(_config);
    expect((await loadFirebaseConfig(file: file)).email, 'e@x');
    file.writeAsStringSync('{"apiKey": "k", "uid": " "}');
    await expectLater(
      loadFirebaseConfig(file: file),
      config('${file.path} is missing or has empty: databaseUrl, projectId, '),
    );
    await expectLater(
      loadFirebaseConfig(file: File(dir.path)),
      config('could not be read'),
    );
  });

  test('the password is trimmed and must be filled in', () async {
    final file = at('password')..writeAsStringSync(' pw\n');
    expect(await readSyncPassword(file: file), 'pw');
    for (final text in ['\n', 'PASTE_HERE']) {
      file.writeAsStringSync(text);
      await expectLater(readSyncPassword(file: file), config('is empty or'));
    }
    file.deleteSync();
    await expectLater(readSyncPassword(file: file), config('could not be'));
  });

  test('credentials are private, and a broken file means signed out', () async {
    final file = at('app/firebase_auth.json');
    final store = FileCredentialStore(file);
    expect(await store.load(), isNull);
    await store.save(_session('one'));
    await store.save(_session('two'));
    expect((await store.load())!.refreshToken, 'two');
    expect(mode(file), 'rw-------');
    expect(file.parent.listSync(), hasLength(1));
    for (final text in ['{', '[]', '{"id_token": 1}']) {
      file.writeAsStringSync(text);
      expect(await store.load(), isNull);
    }
    await store.clear();
    await store.clear();
    expect(file.existsSync(), isFalse);
  });

  test('the password is read only without a session', () async {
    final store = FileCredentialStore(at('auth.json'));
    Future<void> open() async => (await firebaseClientForApp(
      'app',
      config: FirebaseConfig.parse(_config),
      store: store,
      passwordFile: at('none'),
    )).close();
    await expectLater(open(), config('could not be read'));
    await store.save(_session('one'));
    await open();
  });

  test('a device id is made once; an unwritable one is an error', () async {
    final file = at('state/device_id');
    final first = await loadDeviceIdentity(file, legacyId: 'pc');
    expect(first.deviceId, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(first.ownIds, {first.deviceId, 'pc'});
    expect((await loadDeviceIdentity(file)).deviceId, first.deviceId);
    at('plain').writeAsStringSync('');
    await expectLater(
      loadDeviceIdentity(at('plain/id')),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('a missing or broken log reads as empty', () async {
    final file = at('sub/log.json');
    expect(await readLog(file), isEmpty);
    await writeLog(file, logOf({'a': 'mleko ż'}));
    expect(await readLog(file), logOf({'a': 'mleko ż'}));
    file.writeAsBytesSync([0x7b, 0xc5]);
    expect(await readLog(file), isEmpty);
    file.writeAsStringSync('[]');
    expect(await readLog(file), isEmpty);
  });

  test('the key cache is private and refuses a broken key', () async {
    final cache = fileE2eKeyCache(dir, 'app/notes');
    expect(await cache.read(), isNull);
    await cache.write(List.generate(32, (i) => i));
    expect(await cache.read(), List.generate(32, (i) => i));
    final file = dir.listSync().single as File;
    expect(mode(file), 'rw-------');
    file.writeAsStringSync('abc');
    expect(await cache.read(), isNull);
  });

  test('Python and Dart read what the other wrote', () async {
    Future<String> python(String code) async {
      final result = await Process.run(
        'python3',
        ['-c', 'from pathlib import Path\nimport sys\n$code', dir.path],
        environment: {'PYTHONPATH': '../crdt-sync'},
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return (result.stdout as String).trim();
    }

    const imports = '''
import crdt_sync as c
from crdt_sync import _e2e_cache as e, _firebase_auth as a, _store as s
from crdt_sync._device import load_device_identity
d = Path(sys.argv[1])
auth = a.FileCredentialStore(d / "auth.json")
''';
    final key = List.generate(32, (i) => 255 - i);
    final store = FileCredentialStore(at('auth.json'));
    await store.save(_session('dart'));
    await writeLog(at('log.json'), logOf({'a': 'mleko ż'}));
    await fileE2eKeyCache(dir, 'app/notes').write(key);
    await fileE2eCopyMemo(dir, 'app/notes').write('pc=r1');
    final id = (await loadDeviceIdentity(at('id'))).deviceId;

    final seen = await python('''
$imports
got = auth.load()
print(got.refresh_token, got.expires_at.isoformat())
print(load_device_identity(d / "id").device_id)
print(e.read_cached_key(d, "app/notes").hex())
print(e.read_copy_memo(d, "app/notes"))
print(ascii(s.read_log(d / "log.json")["a"].fields["title"][0]))
auth.save(a.FirebaseCredentials("id", "python", got.expires_at))
s.write_log(d / "log.json", s.read_log(d / "log.json"))
e.write_cached_key(d, "x", bytes(range(32)))
e.write_copy_memo(d, "x", "pc=r2")
(d / "id").unlink()
load_device_identity(d / "id")
''');
    expect(seen.split('\n'), [
      'dart 2026-12-31T10:00:00.000005+00:00',
      id,
      key.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      'pc=r1',
      r"'mleko \u017c'",
    ]);
    final session = await store.load();
    expect(session!.refreshToken, 'python');
    expect(session.expiresAt, _session('').expiresAt);
    expect(await readLog(at('log.json')), logOf({'a': 'mleko ż'}));
    expect(await fileE2eKeyCache(dir, 'x').read(), List.generate(32, (i) => i));
    expect(await fileE2eCopyMemo(dir, 'x').read(), 'pc=r2');
    final theirs = at('id').readAsStringSync().trim();
    expect((await loadDeviceIdentity(at('id'))).deviceId, theirs);
  });
}
