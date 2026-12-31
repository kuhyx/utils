import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'fake_screen.dart';

const _off = 'setxkbmap -option srvrkeys:none';
const _back = 'setxkbmap -option ';

void main() {
  Future<GuardBench> armed() async {
    final bench = GuardBench();
    await bench.guard.arm();
    bench.asked();
    return bench;
  }

  test(
    'arming covers the screen, takes the input, turns consoles off',
    () async {
      final bench = GuardBench();
      expect(bench.guard.armed, isFalse);
      expect(await bench.guard.arm(), isTrue);
      expect(bench.asked(), unorderedEquals(['cover', 'grab', _off]));
      expect(bench.drawn, [
        [big],
      ]);
      expect(bench.told, [true]);
      expect(bench.guard.armed && bench.guard.held, isTrue);
    },
  );

  test('the screen is covered before the consoles are off', () {
    final bench = GuardBench();
    final done = bench.guard.arm();
    expect(bench.screen.asked, ['cover', 'grab']);
    expect(bench.guard.held, isTrue);
    return done;
  });

  test('a full pass each second, only a look in between', () async {
    final bench = await armed();
    bench.beats(9);
    expect(bench.asked(), isEmpty);
    bench.beats(1);
    expect(bench.asked(), ['cover', 'grab']);
    bench.beats(10);
    expect(bench.asked(), ['cover', 'grab']);
    expect(bench.told, [true]);
  });

  test('a monitor that comes or goes is drawn at the next beat', () async {
    final bench = await armed();
    bench.screen.on = [big, small];
    bench.beats(1);
    expect(bench.asked(), ['cover', 'grab']);
    bench.screen.on = [];
    bench.beats(1);
    expect(bench.asked(), ['cover', 'grab']);
    expect(bench.drawn, [
      [big],
      [big, small],
      isEmpty,
    ]);
    expect(bench.guard.held, isTrue);
    expect(bench.log.last, contains('the input stays held'));
  });

  test('no word from X changes nothing and is said once', () async {
    final bench = await armed();
    bench.log.clear();
    bench.screen.on = null;
    bench.beats(30);
    expect(bench.drawn, hasLength(1));
    expect(bench.guard.held, isTrue);
    expect(bench.log, hasLength(1));
    bench.screen.on = [big];
    bench.beats(10);
    expect(bench.drawn, hasLength(1));
    expect(bench.log, hasLength(2));
  });

  test('blocked input is asked for five times a second, forever', () async {
    final bench = GuardBench();
    bench.screen.free = false;
    expect(await bench.guard.arm(), isFalse);
    expect(bench.guard.armed, isTrue);
    expect(bench.told, isEmpty);
    bench
      ..asked()
      ..beats(9);
    expect(bench.asked(), List.filled(4, 'grab'));
    bench.log.clear();
    bench.beats(41);
    expect(
      bench.log.where((line) => line.contains('asked for it')),
      hasLength(1),
    );
    bench.screen.free = true;
    bench.beats(2);
    expect(bench.told, [true]);
  });

  test('input that is lost is said to be lost and taken again', () async {
    final bench = await armed();
    bench.screen.free = false;
    bench.beats(10);
    expect(bench.told, [true, false]);
    bench.screen.free = true;
    bench.beats(2);
    expect(bench.told, [true, false, true]);
  });

  test('a password prompt is let in front after two seconds', () async {
    final bench = await armed();
    bench.screen
      ..free = false
      ..prompts = ['pinentry'];
    bench.beats(20);
    expect(bench.asked(), isNot(contains('prompts')));
    bench.beats(10);
    expect(bench.asked().last, 'prompts');
    expect(bench.log.last, contains('pinentry'));
    bench.log.clear();
    bench.beats(10);
    // The lock is not raised over it, and it is raised again last.
    expect(bench.asked(), [
      ...List.filled(4, 'grab'),
      'cover below',
      'grab',
      'prompts',
    ]);
    expect(bench.log, isEmpty);
    bench.screen.free = true;
    bench.beats(2);
    expect(bench.asked(), ['grab', 'raise']);
    bench.beats(8);
    expect(bench.asked(), ['cover', 'grab']);
  });

  test('a prompt that is gone puts the lock in front again', () async {
    final bench = await armed();
    bench.screen
      ..free = false
      ..prompts = ['pinentry'];
    bench.beats(30);
    bench.screen.prompts = [];
    bench.beats(10);
    expect(bench.log.last, contains('is gone'));
    bench
      ..asked()
      ..beats(10);
    expect(bench.asked(), contains('cover'));
  });

  test('the consoles are looked after every thirty passes', () async {
    final bench = await armed();
    bench.beats(280);
    await pumpEventQueue();
    expect(bench.asked(), isNot(contains(startsWith('setxkbmap'))));
    bench.beats(20);
    await pumpEventQueue();
    expect(bench.asked(), contains('setxkbmap -query'));
  });

  test('a failure ends neither the beat nor the hold', () async {
    final bench = await armed();
    for (final call in ['monitors', 'cover', 'grab']) {
      bench.screen.broken = call;
      bench.beats(10);
      expect(bench.log.last, contains('the lock goes on'), reason: call);
    }
    bench.screen.broken = null;
    bench
      ..asked()
      ..beats(10);
    expect(bench.asked(), ['cover', 'grab']);
    expect(bench.guard.armed, isTrue);
  });

  test('suspend stops the beat and lets go', () async {
    final bench = await armed();
    expect(await bench.guard.suspend(held: false), isTrue);
    expect(bench.asked(), ['ungrab', 'hide', _back]);
    expect(bench.told, [true, false]);
    bench.beats(50);
    expect(bench.asked(), isEmpty);
    expect(bench.guard.armed || bench.guard.held, isFalse);
  });

  test('a held exercise keeps the consoles off until it is let go', () async {
    final bench = await armed();
    await bench.guard.suspend(held: true);
    expect(bench.asked(), ['ungrab', 'hide']);
    await bench.guard.suspend(held: false);
    expect(bench.asked(), contains(_back));
  });

  test('arming again after a suspend brings everything back', () async {
    final bench = await armed();
    await bench.guard.suspend(held: false);
    bench.asked();
    expect(await bench.guard.arm(), isTrue);
    expect(bench.asked(), unorderedEquals(['cover', 'grab', _off]));
    bench.beats(10);
    expect(bench.asked(), ['cover', 'grab']);
  });

  test('arming twice keeps one beat', () async {
    final bench = await armed();
    await bench.guard.arm();
    expect(bench.timers, hasLength(1));
  });

  test('a suspend that fails leaves the lock where it is', () async {
    final bench = await armed();
    bench.screen.broken = 'ungrab';
    expect(await bench.guard.suspend(held: false), isFalse);
    expect(bench.guard.armed && bench.guard.held, isTrue);
    expect(bench.screen.shown, isTrue);
    expect(bench.told.last, isTrue);
    expect(bench.asked(), isNot(contains(_back)));
  });

  test('closing lets go once and for good', () async {
    final bench = await armed();
    await Future.wait([bench.guard.close(), bench.guard.close()]);
    expect(bench.asked(), ['ungrab', 'hide', _back]);
    expect(bench.told, [true, false]);
    expect(await bench.guard.arm(), isFalse);
    expect(await bench.guard.suspend(held: false), isFalse);
    bench.beats(20);
    expect(bench.asked(), isEmpty);
  });

  test('closing gives the consoles back whatever fails', () async {
    final bench = await armed();
    bench.deaf = true;
    bench.screen.broken = 'ungrab';
    await bench.guard.close();
    expect(bench.asked(), contains(_back));
    bench.screen.broken = null;
  });

  test('a demo takes the focus once and never the input', () async {
    final bench = GuardBench(policy: const GrabPolicy(mode: LockMode.soft));
    expect(await bench.guard.arm(), isTrue);
    expect(bench.asked(), ['cover', 'focus']);
    bench.beats(20);
    expect(bench.asked(), ['cover', 'cover']);
    await bench.guard.suspend(held: false);
    await bench.guard.arm();
    await bench.guard.close();
    expect(bench.asked(), ['hide', 'cover', 'focus', 'hide']);
    expect(bench.told, isEmpty);
  });

  test('the policy says how often it asks and how often it tells', () async {
    final told = <String>[];
    final bench = GuardBench(
      policy: const GrabPolicy(retry: Duration(milliseconds: 500), logEvery: 2),
      onBlocked: (attempts, prompts) => told.add('$attempts $prompts'),
    );
    bench.screen
      ..free = false
      ..prompts = ['pinentry'];
    await bench.guard.arm();
    bench
      ..asked()
      ..beats(9);
    expect(bench.asked(), ['grab']);
    bench.beats(31);
    expect(told, ['2 []', '4 []', '6 [pinentry]', '8 [pinentry]']);
  });

  test('a policy that asks once goes on without the input', () async {
    final bench = GuardBench(policy: const GrabPolicy(retry: Duration.zero));
    bench.screen.free = false;
    expect(await bench.guard.arm(), isTrue);
    expect(bench.asked(), unorderedEquals(['cover', 'grab', 'focus', _off]));
    bench.beats(20);
    expect(bench.asked(), ['cover', 'cover']);
    expect(bench.log.last, contains('asks only once'));
    expect(bench.guard.held, isFalse);
  });

  test('a local grab leaves the other programs alone', () async {
    final bench = GuardBench(policy: const GrabPolicy(kind: GrabKind.local));
    expect(await bench.guard.arm(), isTrue);
    expect(bench.asked(), unorderedEquals(['cover', 'focus', _off]));
    await bench.guard.close();
    expect(bench.asked(), ['hide', _back]);
  });
}
