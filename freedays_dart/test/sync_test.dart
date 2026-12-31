import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/freedays.dart';
import 'package:test/test.dart';

import 'support.dart';

const today = Day(2026, 10, 20);

void main() {
  test('a day marked or released on one device reaches the other', () async {
    final remote = MemoryRemote();
    final (pc, laptop) = (Home(), Home());
    await pc.days.mark(today + 1);
    await pc.days.pool.sync(client: remote);
    await laptop.days.pool.sync(client: remote);
    expect(await laptop.days.isFreeDay(today + 1), isTrue);
    laptop.now = laptop.now.add(const Duration(minutes: 1));
    await laptop.days.release(today + 1);
    await laptop.days.pool.sync(client: remote);
    await pc.days.pool.sync(client: remote);
    expect(await pc.days.isFreeDay(today + 1), isFalse);
    final same = pc.poolFile.readAsStringSync();
    await pc.days.pool.sync(client: remote);
    expect(pc.poolFile.readAsStringSync(), same);
  });

  test('a day marked during a slow sync is kept', () async {
    final remote = MemoryRemote();
    final home = Home();
    remote.before = () async {
      remote.before = null;
      await home.days.mark(today);
    };
    await home.days.pool.sync(client: remote);
    expect(await home.days.isFreeDay(), isTrue);
    await home.days.pool.sync(client: remote);
    expect(remote.files.values, contains(contains('$today')));
  });

  for (final broken in [true, false]) {
    test('a ${broken ? 'broken' : 'lost'} pool comes back whole', () async {
      final remote = MemoryRemote();
      final (pc, laptop) = (Home(), Home());
      await pc.days.mark(today);
      await laptop.days.mark(today + 1);
      for (final home in [pc, laptop, pc]) {
        await home.days.pool.sync(client: remote);
      }
      if (broken) {
        pc.writePool('{');
      } else {
        pc.poolFile.deleteSync();
      }
      await pc.days.pool.sync(client: remote);
      expect(await pc.days.isFreeDay(today), isTrue);
      expect(await pc.days.isFreeDay(today + 1), isTrue);
      expect(File('${pc.poolFile.path}.broken').existsSync(), broken);
    });
  }

  test('a broken file of a peer is skipped', () async {
    final remote = MemoryRemote()
      ..files['freedays-sync/devices/phone/free_days.json'] = 'junk';
    final home = Home();
    await home.days.mark(today);
    await home.days.pool.sync(client: remote);
    expect(await home.days.isFreeDay(), isTrue);
    expect(remote.files.values.where((text) => text != 'junk'), isNotEmpty);
  });

  test('without a network the pool stays, and the timer is silent', () async {
    final remote = MemoryRemote()
      ..before = () async => throw RemoteSyncError('offline');
    final home = Home();
    await home.days.mark(today);
    await expectLater(
      home.days.pool.sync(client: remote),
      throwsA(isA<SyncUnavailableException>()),
    );
    expect(await home.days.pool.syncQuietly(client: remote), isFalse);
    expect(home.warnings, isEmpty);
    remote.before = () async => throw StateError('a bug');
    expect(await home.days.pool.syncQuietly(client: remote), isFalse);
    expect(home.warnings.single, contains('a bug'));
    expect(await home.days.isFreeDay(), isTrue);
  });
}
