@TestOn('linux')
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:gatelock/src/posix.dart';
import 'package:test/test.dart';

import 'twin.dart';

void main() {
  late Directory dir;
  late List<String> warnings;
  setUp(() {
    dir = tempFolder();
    warnings = [];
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
      warn: warnings.add,
    )..publish();
    addTearDown(arbiter.release);
    return arbiter;
  }

  test('a lower app gives way, but never to a weaker lock', () {
    final diet = locker('diet', kRankDietGuard);
    expect(diet.evaluate().reason, VerdictReason.clear);
    final alarm = locker('alarm', kRankWakeAlarm, vt: false);
    expect(diet.evaluate().reason, VerdictReason.weakerIncumbentArmedAnyway);
    expect(diet.evaluate().mayArm, isTrue);
    expect(warnings.first, contains('locks more weakly'));
    alarm.release();
    locker('alarm', kRankWakeAlarm);
    expect(diet.evaluate().mayArm, isFalse);
    expect(diet.evaluate().blockedBy?.app, 'alarm');
  });

  test('the loser of the screen leaves the text of the holder alone', () {
    final (one, two) = (locker('one', 1), locker('two', 2));
    expect(one.acquireHolder(), isTrue);
    expect(two.acquireHolder(), isFalse);
    expect(two.describeHolder()?.app, 'one');
    one.setGrabHeld(held: true);
    expect(two.describeHolder()?.grabHeld, isTrue);
    one.setGrabHeld(held: false);
    expect(two.describeHolder()?.grabHeld, isFalse);
    expect(heldGrabs(Directory('${dir.path}/claims')), isEmpty);
    one.dropHolder();
    expect(two.describeHolder(), isNull);
    expect(two.acquireHolder(), isTrue);
    expect(two.live(), hasLength(2));
  });

  test('a changed claim keeps its file, so its lock still counts', () {
    final one = locker('one', 1);
    final path = Directory('${dir.path}/claims').listSync().single.path;
    final before = LockableFile.open(path)!;
    addTearDown(before.close);
    one.setGrabHeld(held: true);
    expect(before.isStillNamed, isTrue);
    expect(before.tryLock(), isFalse);
    expect(File(path).readAsStringSync(), contains('"grab_held": true'));
  });

  test('a folder that cannot be made stops publish with an error', () {
    File('${dir.path}/claims').writeAsStringSync('');
    expect(() => locker('one', 1), throwsA(isA<FileSystemException>()));
  });

  test('the runtime folder follows the environment as in Python', () {
    String path(Map<String, String> env) => defaultRuntimeDir(env).path;
    expect(path({'GATELOCK_RUNTIME_DIR': '/x', 'XDG_RUNTIME_DIR': '/y'}), '/x');
    expect(path({'XDG_RUNTIME_DIR': '/run/user/5'}), '/run/user/5/gatelock');
    expect(path({'TMPDIR': dir.path}), '${dir.path}/gatelock-${userId()}');
    expect(path({'TMPDIR': '/none', 'TEMP': ''}), '/tmp/gatelock-${userId()}');
  });
}
