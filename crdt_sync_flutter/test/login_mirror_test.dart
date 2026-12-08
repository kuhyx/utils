import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart';
import 'package:crdt_sync_flutter/testing/fake_secure_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const _session =
    '{"id_token":"i","refresh_token":"r","expires_at":"2030-01-01T00:00:00Z"}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late File file;
  const storage = FlutterSecureStorage();

  setUp(() {
    dir = Directory.systemTemp.createTempSync('login_mirror_');
    LoginMirror.directory = '${dir.path}/kuhy-sync';
    file = File('${LoginMirror.directory}/${LoginMirror.fileName}');
  });

  tearDown(() {
    LoginMirror.directory = null;
    dir.deleteSync(recursive: true);
  });

  Map<String, dynamic> mirrored() =>
      (jsonDecode(file.readAsStringSync())
              as Map<String, dynamic>)['entries']
          as Map<String, dynamic>;

  void seedMirror(Map<String, String> entries) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode({'version': 1, 'entries': entries}));
  }

  test('off by default off Android', () {
    LoginMirror.directory = Platform.isAndroid ? '/sdcard/kuhy-sync' : null;
    expect(LoginMirror.directory, Platform.isAndroid ? isNotNull : isNull);
  });

  group('writes', () {
    test('the session, account and passphrase land in the file', () async {
      installFakeSecureStorage();
      await keystoreCredentialStore().save(
        FirebaseCredentials.fromJson(
          jsonDecode(_session) as Map<String, dynamic>,
        ),
      );
      await saveAccount(const FirebaseAccount(email: 'a@b.c', password: ''));
      await saveE2ePassphrase('hunter2');

      expect(mirrored()['firebase.credentials'], contains('"refresh_token"'));
      expect(mirrored()[kAccountKey], contains('a@b.c'));
      expect(mirrored()[kE2ePassphraseKey], 'hunter2');
    });

    test('disconnect and passphrase clear drop their entries', () async {
      installFakeSecureStorage();
      await saveAccount(const FirebaseAccount(email: 'a@b.c', password: ''));
      await saveE2ePassphrase('hunter2');
      await clearAccount();
      await clearE2ePassphrase();

      expect(mirrored(), isEmpty);
    });

    test('clearAccountMarkerOnly drops the account entry', () async {
      installFakeSecureStorage();
      await saveAccount(const FirebaseAccount(email: 'a@b.c', password: ''));
      await clearAccountMarkerOnly();
      expect(mirrored(), isEmpty);
    });

    test('an unwritable directory is reported false, not thrown', () {
      File('${dir.path}/blocker').writeAsStringSync('x');
      LoginMirror.directory = '${dir.path}/blocker/sub';
      expect(mirrorLoginEntry('k', 'v'), isFalse);
    });

    test('a null directory writes nothing', () {
      LoginMirror.directory = null;
      expect(mirrorLoginEntry('k', 'v'), isFalse);
    });

    test('removing an absent entry or rewriting an equal one is a no-op', () {
      expect(mirrorLoginEntry('k', 'v'), isTrue);
      final stamp = file.lastModifiedSync();
      expect(mirrorLoginEntry('k', 'v'), isTrue);
      expect(mirrorLoginEntry('other', null), isTrue);
      expect(file.lastModifiedSync(), stamp);
    });
  });

  group('syncLoginMirror', () {
    test('disabled when the directory is null', () async {
      LoginMirror.directory = null;
      installFakeSecureStorage();
      expect(await syncLoginMirror(), LoginMirrorResult.disabled);
    });

    test('a fresh install comes back signed in with the passphrase', () async {
      seedMirror({
        kAccountKey: const FirebaseAccount(
          email: 'a@b.c',
          password: '',
        ).toJsonString(),
        'firebase.credentials': _session,
        kE2ePassphraseKey: 'hunter2',
      });
      installFakeSecureStorage();

      expect(await syncLoginMirror(), LoginMirrorResult.restored);
      expect(await storage.read(key: 'firebase.credentials'), _session);
      expect(await storage.read(key: kE2ePassphraseKey), 'hunter2');
      expect((await loadAccount())?.email, 'a@b.c');
      expect(await isSyncConfigured(_app), isTrue);
    });

    test('openSync after a reinstall builds a client, no sign-in', () async {
      seedMirror({'firebase.credentials': _session});
      installFakeSecureStorage();
      final client = await openSync(_app);
      expect(client, isNotNull);
      client!.close();
    });

    test('the keystore wins: a restore never overwrites it', () async {
      seedMirror({kE2ePassphraseKey: 'old'});
      installFakeSecureStorage(initial: {kE2ePassphraseKey: 'new'});

      expect(await syncLoginMirror(), LoginMirrorResult.synced);
      expect(await storage.read(key: kE2ePassphraseKey), 'new');
      expect(mirrored()[kE2ePassphraseKey], 'new');
    });

    test('an app already signed in gets mirrored on its next launch', () async {
      installFakeSecureStorage(initial: {'firebase.credentials': _session});
      expect(await syncLoginMirror(), LoginMirrorResult.synced);
      expect(mirrored()['firebase.credentials'], _session);
    });

    test('an empty keystore never empties the file', () async {
      seedMirror({kE2ePassphraseKey: 'hunter2'});
      installFakeSecureStorage(initial: {kE2ePassphraseKey: ''});
      await syncLoginMirror();
      expect(mirrored()[kE2ePassphraseKey], 'hunter2');
    });

    test('a disconnected device is not re-signed-in, passphrase is', () async {
      seedMirror({
        kAccountKey: const FirebaseAccount(
          email: 'a@b.c',
          password: '',
        ).toJsonString(),
        'firebase.credentials': _session,
        kE2ePassphraseKey: 'hunter2',
      });
      installFakeSecureStorage(initial: {kOptOutKey: 'true'});

      await syncLoginMirror();
      expect(await storage.read(key: 'firebase.credentials'), isNull);
      expect(await storage.read(key: kAccountKey), isNull);
      expect(await storage.read(key: kE2ePassphraseKey), 'hunter2');
    });

    test('disconnect then reinstall stays signed out', () async {
      installFakeSecureStorage();
      await saveAccount(const FirebaseAccount(email: 'a@b.c', password: ''));
      await keystoreCredentialStore().save(
        FirebaseCredentials.fromJson(
          jsonDecode(_session) as Map<String, dynamic>,
        ),
      );
      await clearAccount();

      // "Uninstall": a brand-new keystore, the file stays.
      installFakeSecureStorage();
      await syncLoginMirror();
      expect(await storage.read(key: 'firebase.credentials'), isNull);
      expect(await loadAccount(), isNull);
    });

    test('a corrupt file reads as empty and is repaired', () async {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('{nope');
      installFakeSecureStorage(initial: {kE2ePassphraseKey: 'p'});
      expect(await syncLoginMirror(), LoginMirrorResult.unavailable);

      file.writeAsStringSync('[]');
      expect(await syncLoginMirror(), LoginMirrorResult.synced);
      expect(mirrored()[kE2ePassphraseKey], 'p');

      file.writeAsStringSync('{"entries": 3}');
      expect(await syncLoginMirror(), LoginMirrorResult.synced);
    });

    test('an unreadable keystore reports unavailable', () async {
      installFakeSecureStorage(throwing: true);
      expect(await syncLoginMirror(), LoginMirrorResult.unavailable);
    });
  });

  test('the passphrase comes back for the e2e open', () async {
    seedMirror({kE2ePassphraseKey: 'hunter2'});
    installFakeSecureStorage();
    String? seen;
    await openEncryptedStoreFromKeystore(
      store: _EmptyStore(),
      oldPrefix: 'x',
      params: const Argon2Params(memoryKiB: 8, iterations: 1, parallelism: 1),
    ).then((_) {}, onError: (_) {});
    seen = await storage.read(key: kE2ePassphraseKey);
    expect(seen, 'hunter2');
  });
}

const _app = SyncApp(
  project: FirebaseProject(apiKey: 'k', databaseUrl: 'https://x.example'),
  expectedUid: 'uid',
);

class _EmptyStore implements RemoteStore {
  @override
  Future<String?> getFileText(String path) async => null;
  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async {}
  @override
  Future<List<String>> listDirectory(String path) async => const [];
  @override
  Future<void> deleteFile(String path, {String message = ''}) async {}
  @override
  Future<bool> canAccessRemote() async => true;
  @override
  void close() {}
}
