import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('opens over the monitors, holds the input, gives all back', () async {
    final bench = WindowBench();
    final window = bench.window;
    await window.open();
    expect(bench.screen.shown, isTrue);
    expect(window.monitors, [big]);
    expect(bench.arbiter.claim.grabHeld, isTrue);
    expect(bench.arbiter.holdsScreen, isTrue);
    expect(bench.shown, 1);
    expect(bench.claims, ['gate']);

    await window.close();
    expect(bench.screen.shown, isFalse);
    expect(bench.screen.asked, contains('ungrab'));
    expect(bench.screen.asked.last, startsWith('setxkbmap'));
    expect(bench.claims, isEmpty);
    expect(bench.beats.where((beat) => beat.isActive), isEmpty);
  });

  test('a second open and a resume after the end do nothing', () async {
    final bench = WindowBench();
    await bench.window.open();
    await bench.window.open();
    expect(bench.beats, hasLength(2));
    await bench.window.close();
    await bench.window.resume();
    expect(bench.screen.shown, isFalse);
    expect(await bench.window.suspend(), isFalse);
  });

  test('no window before its turn', () async {
    final turn = Completer<Object?>();
    final bench = WindowBench(takeTurn: (_) => turn.future);
    unawaited(bench.window.open());
    await pumpEventQueue();
    expect(bench.claims, ['gate']);
    expect(bench.screen.asked, isEmpty);
    turn.complete(null);
    await pumpEventQueue();
    expect(bench.screen.shown, isTrue);
  });

  test('closed while it waits, it never shows', () async {
    final turn = Completer<Object?>();
    final bench = WindowBench(takeTurn: (_) => turn.future);
    final opening = bench.window.open();
    await bench.window.close();
    turn.complete(null);
    await opening;
    expect(bench.screen.asked, isNot(contains('cover')));
    expect(bench.claims, isEmpty);
  });

  test('without the queue it does not wait', () async {
    final bench = WindowBench(takeTurn: (_) => Completer<Object?>().future);
    await bench.window.open(wait: false);
    expect(bench.screen.shown, isTrue);
  });

  test('a queue that fails locks at once', () async {
    final bench = WindowBench(takeTurn: (_) => throw StateError('queue'));
    await bench.window.open();
    expect(bench.screen.shown, isTrue);
    expect(bench.log.first, contains('no turn, locking now'));
  });

  test('says that it is shown only once it has the input', () async {
    final bench = WindowBench(over: FakeScreen()..free = false);
    await bench.window.open();
    await bench.window.look();
    expect(bench.shown, 0);
    bench.screen.free = true;
    bench
      ..tick(beatPause)
      ..tick(beatPause);
    await bench.window.look();
    expect(bench.shown, 1);
    await bench.window.look();
    expect(bench.shown, 1);
  });

  test('with a retry of zero it says so without the input', () async {
    final bench = WindowBench(
      policy: const GrabPolicy(retry: Duration.zero),
      over: FakeScreen()..free = false,
    );
    await bench.window.open();
    expect(bench.shown, 1);
  });

  test('stands down and comes back; the claim stays', () async {
    final bench = WindowBench();
    final window = bench.window;
    await window.open();
    expect(await window.suspend(), isTrue);
    expect(bench.screen.shown, isFalse);
    expect(bench.claims, ['gate']);
    expect(bench.arbiter.claim.grabHeld, isFalse);
    await window.resume();
    expect(bench.screen.shown, isTrue);
    expect(bench.arbiter.claim.grabHeld, isTrue);
  });

  group('the consoles', () {
    late WindowBench bench;
    int changes() =>
        bench.screen.asked.where((one) => one.startsWith('setxkbmap')).length;

    setUp(() async {
      bench = WindowBench();
      await bench.window.open();
    });

    test('open when the lock stands down', () async {
      final before = changes();
      expect(await bench.window.suspend(), isTrue);
      expect(changes(), greaterThan(before));
    });

    test('stay shut while another program holds the screen', () async {
      final before = changes();
      expect(await bench.window.suspend(held: true), isTrue);
      expect(bench.screen.shown, isFalse);
      expect(changes(), before);
      await bench.window.freeConsoles();
      expect(changes(), greaterThan(before));
    });

    test('are not opened under the lock, nor under a stronger one', () async {
      var before = changes();
      await bench.window.freeConsoles();
      expect(changes(), before);
      bench.claimant('strong', 200).publish();
      await bench.window.look();
      await bench.window.suspend(held: true);
      before = changes();
      await bench.window.freeConsoles();
      expect(changes(), before);
    });
  });

  test('a lock that cannot stand down stays', () async {
    final bench = WindowBench();
    await bench.window.open();
    bench.screen.broken = 'ungrab';
    expect(await bench.window.suspend(), isFalse);
    expect(bench.window.guard.armed, isTrue);
  });

  test('opened down, it only takes its turn', () async {
    final bench = WindowBench();
    await bench.window.open(down: true);
    expect(bench.claims, ['gate']);
    expect(bench.screen.asked, isEmpty);
    await bench.window.resume();
    expect(bench.screen.shown, isTrue);
  });

  group('a stronger lock', () {
    test('hides it until that one is gone', () async {
      final bench = WindowBench();
      await bench.window.open();
      final strong = bench.claimant('strong', 200)..publish();
      await bench.window.look();
      expect(bench.screen.shown, isFalse);
      expect(bench.arbiter.holdsScreen, isFalse);
      strong.release();
      await bench.window.look();
      expect(bench.screen.shown, isTrue);
      expect(bench.arbiter.holdsScreen, isTrue);
    });

    test('a resume waits for it', () async {
      final bench = WindowBench();
      await bench.window.open();
      final strong = bench.claimant('strong', 200)..publish();
      await bench.window.look();
      expect(await bench.window.suspend(), isTrue);
      await bench.window.resume();
      expect(bench.screen.shown, isFalse);
      strong.release();
      await bench.window.look();
      expect(bench.screen.shown, isTrue);
    });

    test('a lock that was stood down meanwhile stays down', () async {
      final bench = WindowBench();
      await bench.window.open();
      final strong = bench.claimant('strong', 200)..publish();
      await bench.window.look();
      await bench.window.suspend();
      strong.release();
      await bench.window.look();
      expect(bench.screen.shown, isFalse);
    });

    test('that locks more weakly changes nothing', () async {
      final bench = WindowBench();
      await bench.window.open();
      bench.claimant('weak', 200, grab: 'none').publish();
      await bench.window.look();
      expect(bench.screen.shown, isTrue);
    });
  });

  group('the end', () {
    test('runs the teardown once, while the screen is held', () async {
      var runs = 0;
      late final WindowBench bench;
      bench = WindowBench(
        onClose: () {
          runs++;
          expect(bench.screen.shown, isTrue);
        },
      );
      await bench.window.open();
      await Future.wait([bench.window.close(), bench.window.close()]);
      expect(runs, 1);
      expect(bench.window.closing, isTrue);
    });

    test('comes even when the teardown throws', () async {
      final bench = WindowBench(onClose: () => throw StateError('app'));
      await bench.window.open();
      await bench.window.close();
      expect(bench.screen.shown, isFalse);
      expect(bench.claims, isEmpty);
      expect(bench.log.last, contains('the lock closes on after'));
    });

    testWidgets('comes even when the teardown never answers', (tester) async {
      final bench = WindowBench(onClose: () => Completer<void>().future);
      await bench.window.open();
      var over = false;
      unawaited(bench.window.close().then((_) => over = true));
      await tester.pump(kClosePatience - const Duration(seconds: 1));
      expect(over, isFalse);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(over, isTrue);
      expect(bench.screen.shown, isFalse);
    });
  });

  test('a failure leaves a mark until it is cleared', () {
    final window = WindowBench().window;
    var told = 0;
    window
      ..addListener(() => told++)
      ..fail()
      ..fail();
    expect(window.failed, isTrue);
    window.clearFailure();
    expect(window.failed, isFalse);
    expect(told, 2);
  });

  test('the first keys go to the primary monitor, else to the first', () async {
    final screen = FakeScreen()..on = [small, big];
    final bench = WindowBench(over: screen);
    expect(bench.window.main, isNull);
    await bench.window.open();
    expect(bench.window.main, big);
    screen.on = [small];
    bench.tick(beatPause);
    expect(bench.window.main, small);
  });

  group('the strip', () {
    late WindowBench bench;
    StripContent? content;
    var ends = 0;

    setUp(() async {
      ends = 0;
      content = const StripContent('Study', ['5:00']);
      bench = WindowBench();
      await bench.window.open();
    });

    Future<void> show() async {
      await bench.window.suspend();
      bench.window.showStrip(() => content, onEnd: () => ends++);
    }

    test('shows in the corner and ends when it has nothing to say', () async {
      await show();
      final strip = bench.screen.strip!;
      expect(strip.width, 2 * kStripWidth);
      expect(strip.left + strip.width, lessThan(big.area.width));
      expect(bench.window.strip?.title, 'Study');
      content = null;
      bench.tick(kStripPause);
      expect(bench.window.strip, isNull);
      expect(bench.screen.shown, isFalse);
      expect(ends, 1);
      bench.tick(kStripPause);
      expect(ends, 1);
    });

    test('is on the monitor that the app names, or on none', () async {
      Monitor? free;
      bench = WindowBench(stripOn: (_) => free);
      await bench.window.open();
      await show();
      expect(bench.window.strip, isNull);
      free = bench.window.monitors.last;
      bench.tick(kStripPause);
      expect(bench.window.stripMonitor, free);
      expect(bench.screen.strip!.left, greaterThanOrEqualTo(free.area.left));
      free = null;
      bench.tick(kStripPause);
      expect(bench.window.strip, isNull);
      expect(ends, 0);
    });

    test('never covers the lock itself', () async {
      bench.window.showStrip(() => content);
      expect(bench.window.strip, isNull);
    });

    test('goes when the lock comes back', () async {
      await show();
      await bench.window.resume();
      expect(bench.window.strip, isNull);
      expect(bench.screen.shown, isTrue);
      expect(ends, 0);
    });

    test('goes at the end', () async {
      await show();
      await bench.window.close();
      expect(bench.screen.shown, isFalse);
      expect(bench.window.strip, isNull);
    });

    test('is not drawn over a stronger lock', () async {
      final strong = bench.claimant('strong', 200)..publish();
      await show();
      expect(bench.window.strip, isNull);
      strong.release();
      bench.tick(kStripPause);
      expect(bench.window.strip, isNotNull);
      strong.publish();
      bench.tick(kStripPause);
      expect(bench.window.strip, isNull);
      expect(bench.screen.shown, isFalse);
    });

    test('waits while no monitor is on', () async {
      bench.screen.on = [];
      await show();
      expect(bench.window.strip, isNull);
      expect(ends, 0);
    });
  });

  group('a run', () {
    ErrorReporter errors(WindowBench bench) => ErrorReporter(
      app: 'gate',
      repo: 'utils',
      spool: '${bench.folder.path}/errors',
      warn: bench.log.add,
    );

    test('stopped before there is a window ends as stopped', () {
      final codes = <int>[];
      GateRun(errors(WindowBench())).stop(codes.add);
      expect(codes, [kStoppedEarly]);
    });

    testWidgets('marks a failure and closes on a stop', (tester) async {
      final bench = WindowBench();
      final run = GateRun(errors(bench))..failed(StateError('early'), null);
      expect(run.window, isNull);
      run.show(bench.window, const SizedBox());
      await bench.window.open();
      run.failed(StateError('late'), StackTrace.current);
      expect(bench.window.failed, isTrue);
      final codes = <int>[];
      run.stop(codes.add);
      await bench.window.closed;
      expect(codes, isEmpty);
      expect(bench.screen.shown, isFalse);
    });
  });
}
