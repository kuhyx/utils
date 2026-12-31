/// Junk from a cache or a peer degrades; it never stops a sync.
library;

import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:test/test.dart';

import 'e2e_fakes.dart';

void main() {
  test('a sync state of the wrong shape is ignored', () {
    final state = SyncState.fromJson({
      'pushed_rev': 7,
      'peer_revs': {'pc': 'abc', 'phone': 3},
    });
    expect(state.pushedRev, isNull);
    expect(state.peerRevs, {'pc': 'abc'});
    expect(SyncState.fromJson({'peer_revs': []}).peerRevs, isEmpty);
  });

  test('a field that is no pair is a format error', () {
    for (final field in [
      <Object?>[],
      ['x'],
      ['x', 'y', 'z'],
    ]) {
      expect(
        () => Record.fromJson({
          'id': 'a',
          'fields': {'t': field},
          'deleted': false,
        }),
        throwsFormatException,
      );
    }
  });

  test('an envelope with a clock that is no text cannot be opened', () async {
    final key = await E2eKey.fromBytes(List.filled(32, 1));
    for (final name in ['dh', 'h']) {
      final text = jsonEncode({
        'v': 1,
        'r': {
          'a': {'d': false, 'p': 'AAAA', name: 5},
        },
      });
      await expectLater(
        openLogText(text, key.cipher(), path: 'p'),
        throwsA(isA<E2eDecryptError>()),
      );
    }
  });

  group('copy memo', () {
    const old = 'app/notes';
    const revs = 'app/revs/phone';

    test('spares the next process the copy until a revision moves', () async {
      String? kept;
      final memo = E2eCopyMemo(
        read: () async => kept,
        write: (print) async => kept = print,
      );
      final remote = MemoryRemote({
        '$old/phone/log.json': encodeLog(logOf({'a': 'milk'})),
        revs: 'r1',
      });
      Future<int> readsInNewProcess(RemoteStore store) async {
        resetE2eCopyMemo();
        remote.reads.clear();
        final state = await openEncryptedStore(
          store: store,
          oldPrefix: old,
          readPassphrase: () async => 'pw',
          params: cheapArgon,
          copyMemo: memo,
        );
        expect(state, isA<E2eReady>());
        return remote.reads.where((p) => p.startsWith('$old/')).length;
      }

      expect(await readsInNewProcess(remote), 1);
      expect(kept, 'phone=r1');
      expect(await readsInNewProcess(remote), 0);
      remote.files[revs] = 'r2';
      expect(await readsInNewProcess(remote), 1);
      // A backend that cannot tell copies each time and leaves the memo alone.
      expect(await readsInNewProcess(PlainRemote(remote)), 1);
      expect(kept, 'phone=r2');
    });
  });
}
