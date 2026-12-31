@TestOn('linux')
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'twin.dart';

void main() {
  late Directory dir;
  late List<String> warnings;
  late List<(List<String>, int)> states;
  late Duration time;
  setUp(() {
    dir = tempFolder();
    warnings = [];
    states = [];
    time = Duration.zero;
  });

  Arbiter locker(String app, int rank) {
    final arbiter = Arbiter(
      app,
      rank,
      grab: 'global',
      disableVt: true,
      runtimeDir: dir,
      warn: warnings.add,
    )..publish();
    addTearDown(arbiter.release);
    return arbiter;
  }

  Future<QueueResult> wait(
    Arbiter arbiter, {
    Duration poll = kQueuePoll,
    void Function()? onNap,
  }) => waitForTurn(
    arbiter,
    poll: poll,
    elapsed: () => time,
    sleep: (nap) async {
      time += nap;
      onNap?.call();
    },
    onState: (apps, at) => states.add((apps, at.inSeconds)),
  );

  test('a free screen costs only the grace', () async {
    final diet = locker('diet', kRankDietGuard);
    locker('lower', 1);
    final result = await wait(diet);
    expect((result.queued, result.timedOut), (false, false));
    expect(result.waited, kStartupGrace);
    expect(states.single.$1, isEmpty);
  });

  test('a stronger one that starts in the grace is seen', () async {
    final diet = locker('diet', kRankDietGuard);
    Arbiter? alarm;
    final result = await wait(
      diet,
      onNap: () {
        if (alarm == null) {
          alarm = locker('alarm', kRankWakeAlarm);
        } else if (time.inSeconds > 700) {
          alarm!.release();
        }
      },
    );
    expect(result.blockedBy, ['alarm']);
    expect(result.timedOut, isFalse);
    // The first sight, two heartbeats and the end.
    expect([for (final (_, at) in states) at], [1, 301, 601, 701]);
    expect(states.last.$1, isEmpty);
    expect(
      warnings.where((line) => line.contains('still waiting')),
      hasLength(2),
    );
  });

  test('past the deadline it locks anyway', () async {
    final diet = locker('diet', kRankDietGuard);
    locker('alarm', kRankWakeAlarm);
    final result = await wait(diet, poll: const Duration(minutes: 20));
    expect(result.timedOut, isTrue);
    expect(result.waited, greaterThanOrEqualTo(kQueueDeadline));
    expect(warnings.last, contains('arming anyway'));
  });

  test('a release that is not real does not hold up the queue', () async {
    final diet = locker('diet', kRankDietGuard);
    locker(kAgentApp, kAgentRank);
    expect((await wait(diet)).queued, isFalse);
    expect(warnings.single, contains('it names no live lock'));
  });
}
