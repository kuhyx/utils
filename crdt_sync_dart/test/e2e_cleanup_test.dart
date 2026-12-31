/// Clearing the old plaintext prefix, and what a cleanup must never lose.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:test/test.dart';

import 'e2e_fakes.dart';

const _old = 'app/notes';
const _phone = '$_old/phone/log.json';

/// Fails to read [broken]; runs [onDelete] before each delete.
class _FlakyRemote extends MemoryRemote {
  String? broken;
  void Function()? onDelete;

  @override
  Future<String?> getFileText(String path) {
    if (path == broken) throw RemoteSyncError('offline');
    return super.getFileText(path);
  }

  @override
  Future<void> deleteFile(String path, {String message = ''}) {
    onDelete?.call();
    return super.deleteFile(path, message: message);
  }
}

void main() {
  final layout = E2eLayout.of(_old);
  late _FlakyRemote remote;
  late E2eKey key;

  Future<void> copy() => copyToEncrypted(
    store: remote,
    key: key,
    fromPrefix: _old,
    layout: layout,
  );

  Future<bool> delete() => deletePlaintextPrefix(
    store: remote,
    key: key,
    fromPrefix: _old,
    layout: layout,
  );

  Future<List<String>> clear({String passphrase = 'pw', bool apply = true}) =>
      clearPlaintextPrefix(
        store: remote,
        oldPrefix: _old,
        passphrase: passphrase,
        apply: apply,
      );

  Matcher locked(String text) => throwsA(
    isA<E2eLockedError>().having((e) => '$e', 'text', contains(text)),
  );

  setUp(() async {
    remote = _FlakyRemote();
    remote.files[_phone] = encodeLog(logOf({'a': 'milk'}));
    key = await unlockE2e(
      store: remote,
      pathPrefix: layout.prefix,
      passphrase: 'pw',
      params: cheapArgon,
      e2ePath: layout.e2ePath,
    );
  });

  test('a blob that cannot be read stops the cleanup', () async {
    await copy();
    remote.files['$_old/pc/log.json'] = encodeLog(logOf({'b': 'tea'}));
    remote.broken = '$_old/pc/log.json';
    await expectLater(delete(), throwsA(isA<RemoteSyncError>()));
    await expectLater(clear(), throwsA(isA<RemoteSyncError>()));
    expect(remote.files, contains(_phone));
  });

  test('a blob written during the cleanup stays', () async {
    await copy();
    const late = '$_old/pc/log.json';
    remote.onDelete = () => remote.files[late] = encodeLog(logOf({'b': 'tea'}));
    expect(await delete(), isTrue);
    expect(remote.files, isNot(contains(_phone)));
    expect(remote.files, contains(late));
  });

  test('an empty old log has nothing to lose', () async {
    remote.files['$_old/pc/log.json'] = '{}';
    await copy();
    expect(await delete(), isTrue);
    expect(remote.files.keys.where((k) => k.startsWith('$_old/')), isEmpty);
  });

  test('an undecryptable copy counts as missing', () async {
    await copy();
    remote.files['${layout.prefix}/phone/log.json'] = '{"v":1,"b":"AAAA"}';
    expect(
      await unverifiedBlobs(
        store: remote,
        key: key,
        fromPrefix: _old,
        layout: layout,
      ),
      ['phone/log.json'],
    );
  });

  test('clear lists first and deletes only when told to', () async {
    await copy();
    expect(await clear(apply: false), [_phone]);
    expect(remote.files, contains(_phone));
    expect(await clear(), [_phone]);
    expect(remote.files, isNot(contains(_phone)));
  });

  test('clear refuses an unverified copy and a wrong passphrase', () async {
    await expectLater(clear(), locked('copy not verified for phone/log.json'));
    await expectLater(clear(passphrase: 'x'), locked('wrong'));
    expect(remote.files, contains(_phone));
  });

  test('clear never creates a header', () async {
    remote.files.remove(layout.e2ePath);
    await expectLater(clear(), locked('no e2e header at ${layout.e2ePath}'));
    expect(remote.files.keys, [_phone]);
  });
}
