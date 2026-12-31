@TestOn('linux')
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'twin.dart';

void main() {
  late Directory dir;
  late List<String> log;
  late List<String> did;
  late Duration now;
  setUp(() {
    dir = tempFolder();
    (log, did, now) = ([], [], Duration.zero);
  });

  Arbiter locker(
    String app,
    int rank, {
    String grab = 'global',
    bool vt = true,
  }) {
    final arbiter = Arbiter(
      app,
      rank,
      grab: grab,
      disableVt: vt,
      runtimeDir: dir,
      warn: log.add,
    )..publish();
    addTearDown(arbiter.release);
    return arbiter;
  }

  StepBack stepBack(
    Arbiter arbiter, {
    bool Function()? armed,
    Future<void> Function()? hide,
    Future<void> Function()? rearm,
  }) => StepBack(
    arbiter,
    armed: armed ?? () => true,
    hide: hide ?? () async => did.add('hide'),
    rearm: rearm ?? () async => did.add('rearm'),
    uptime: () => now,
  );

  test('gives way to a stronger lock and comes back after it', () async {
    final mine = locker('diet', 100)
      ..acquireHolder()
      ..setGrabHeld(held: true);
    final lock = stepBack(mine);
    await lock.tick();
    expect(did, isEmpty);
    final alarm = locker('alarm', 300);
    await lock.tick();
    expect(did, ['hide']);
    expect((lock.suspended, mine.holdsScreen), (true, false));
    expect(mine.claim.grabHeld, isFalse);
    expect(alarm.live(), hasLength(2), reason: 'the claim stays');
    expect(log.single, startsWith('diet (rank 100) steps back: alarm (rank'));
    now = const Duration(milliseconds: 2500);
    await lock.tick();
    expect(did, ['hide']);
    alarm.release();
    await lock.tick();
    expect(did, ['hide', 'rearm']);
    expect((lock.suspended, mine.holdsScreen), (false, true));
    expect(log.last, startsWith('diet re-arms after 2s stepped back'));
  });

  test('comes back after six hours in any case', () async {
    final lock = stepBack(locker('diet', 100));
    locker('alarm', 300);
    await lock.tick();
    now = kQueueDeadline;
    await lock.tick();
    expect(did, ['hide', 'rearm']);
    expect(log[1], startsWith('diet waited 21600s stepped back and gave up'));
  });

  test('a lock that is not on the screen has nothing to take away', () async {
    final lock = stepBack(locker('diet', 100), armed: () => false);
    locker('alarm', 300);
    await lock.tick();
    expect(did, isEmpty);
    expect(lock.suspended, isFalse);
  });

  test('tries again after a failure, and never twice at once', () async {
    final alarm = locker('alarm', 300);
    var broken = true;
    final gate = Completer<void>();
    final lock = stepBack(
      locker('diet', 100),
      hide: () async => throw StateError('no window'),
      rearm: () async {
        if (broken) throw StateError('no i3');
        did.add('rearm');
        await gate.future;
      },
    );
    await lock.tick();
    expect(lock.suspended, isTrue);
    expect(log.last, contains('no window'));
    alarm.release();
    await lock.tick();
    expect(log.last, contains('no i3'));
    expect(lock.suspended, isTrue);
    broken = false;
    final first = lock.tick();
    await lock.tick();
    gate.complete();
    await first;
    expect(did, ['rearm']);
    expect(lock.suspended, isFalse);
  });

  test('Python gives way to the same locks', () async {
    final twin = await Twin.start();
    final random = Random(823);
    final lock = stepBack(locker('dart', 100, grab: 'local'));
    final id = await twin.call('make', {
      'app': 'python',
      'rank': 100,
      'grab': 'local',
      'vt': true,
      'path': dir.path,
    });
    var away = 0;
    for (var i = 0; i < 200; i++) {
      final other = locker(
        'other',
        [50, 99, 100, 101, 300][random.nextInt(5)],
        grab: ['none', 'local', 'global'][random.nextInt(3)],
        vt: random.nextBool(),
      );
      await lock.tick();
      expect(
        lock.suspended,
        await twin.call('step_back', {'id': id}),
        reason: other.claim.toJson(),
      );
      if (lock.suspended) away++;
      if (random.nextBool()) other.release();
      await lock.tick();
      expect(lock.suspended, await twin.call('step_back', {'id': id}));
      other.release();
    }
    expect(away, greaterThan(5));
  });
}
