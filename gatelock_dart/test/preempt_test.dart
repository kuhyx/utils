@TestOn('linux')
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'twin.dart';

void main() {
  late Directory dir;
  late List<String> log;
  late List<int> ended;
  setUp(() {
    dir = tempFolder();
    (log, ended) = ([], []);
  });

  Arbiter locker(String app, int rank) {
    final arbiter = Arbiter(
      app,
      rank,
      grab: 'global',
      disableVt: true,
      runtimeDir: dir,
      warn: log.add,
    )..publish();
    addTearDown(arbiter.release);
    return arbiter;
  }

  GrabBlocked blocked(
    Arbiter arbiter, {
    bool preempt = true,
    bool dies = true,
  }) => GrabBlocked(
    arbiter,
    GrabPolicy(preemptWeakerHolder: preempt),
    kill: (pid, signal) {
      expect(signal, ProcessSignal.sigterm);
      ended.add(pid);
      return dies;
    },
  );

  test('a weaker holder is asked to end, once', () {
    locker('diet', 100).acquireHolder();
    blocked(locker('alarm', 300))
      ..report(25, [])
      ..report(50, []);
    expect(ended, [pid]);
    expect(log, hasLength(3));
    expect(log.first, contains('held by gatelock app diet (rank 100, pid'));
    expect(log[1], startsWith('preempting weaker holder diet'));
  });

  test('a signal that fails is said', () {
    locker('diet', 100).acquireHolder();
    blocked(locker('alarm', 300), dies: false).report(25, []);
    expect(log.last, 'could not signal holder pid $pid');
  });

  test('a holder of the same rank, or without leave, is only named', () {
    locker('diet', 300).acquireHolder();
    final alarm = locker('alarm', 300);
    blocked(alarm).report(25, []);
    blocked(locker('top', 900), preempt: false).report(25, []);
    expect(ended, isEmpty);
    expect(log, hasLength(2));
  });

  test('this app itself is never the one that blocks', () {
    final mine = locker('diet', 100)..acquireHolder();
    blocked(mine).report(25, ['pinentry', 'lxpolkit']);
    expect(log.single, contains('no other gatelock app holds it'));
    expect(log.single, endsWith('prompt on screen: pinentry, lxpolkit'));
    expect(ended, isEmpty);
  });
}
