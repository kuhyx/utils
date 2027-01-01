@TestOn('vm')
library;

import 'package:crdt_sync/crdt_sync.dart' show E2eLockedError;
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:test/test.dart';

import 'support/e2e_fixture.dart';
import 'support/live_rtdb.dart';

void main() {
  late LiveRtdb fake;
  late RtdbClient db;
  setUp(() async {
    fake = await LiveRtdb.start();
    db = fake.tutorClient(sealed: false);
  });
  tearDown(() async {
    db.close();
    await fake.close();
  });

  Matcher locked(String why) => throwsA(
    isA<E2eLockedError>().having((e) => e.message, 'message', contains(why)),
  );

  test('the header is made once; a wrong passphrase is refused', () async {
    final key = await unlockRelay(db, 'pw', params: fastArgon);
    final path = _pathOfHeader(fake);
    final header = fake.at(path);
    expect(
      header,
      isA<String>().having((h) => h, 'text', contains('argon2id')),
    );
    final again = await unlockRelay(db, 'pw', params: fastArgon);
    expect(again.bytes, key.bytes);
    expect(fake.at(path), header);
    await expectLater(
      unlockRelay(db, 'other', params: fastArgon),
      locked('wrong'),
    );
    await expectLater(unlockRelay(db, ''), locked('no crdt-sync passphrase'));
  });

  test('an unreadable header is never written over', () async {
    await unlockRelay(db, 'pw', params: fastArgon);
    final path = _pathOfHeader(fake);
    for (final bad in <Object>[
      {'not': 'a header'},
      'junk',
      7,
    ]) {
      fake.write(path, bad);
      await expectLater(
        unlockRelay(db, 'pw', params: fastArgon),
        throwsA(isA<E2eLockedError>()),
      );
      expect(fake.at(path), bad);
    }
  });

  test('the store lists nothing and never deletes', () async {
    final store = HeaderStore(db);
    expect(await store.listDirectory('x'), isEmpty);
    expect(await store.canAccessRemote(), isTrue);
    expect(() => store.deleteFile('x'), throwsUnsupportedError);
  });
}

/// The one thing that the unlock wrote.
String _pathOfHeader(LiveRtdb fake) =>
    fake.log.firstWhere((line) => line.startsWith('PUT ')).substring(4);
