@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'twin.dart';

const _patience = Duration(milliseconds: 250);

/// A question that the test answers.
class _Question implements XQuestion {
  @override
  bool answered = false;

  bool closed = false;

  @override
  Future<int?> get answer async => null;

  @override
  void close() => closed = true;
}

/// A server that listens, answers nobody and does nothing else.
const _mute = '''
import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.bind(sys.argv[1])
s.listen(64)
print("up", flush=True)
time.sleep(60)
''';

void main() {
  late Duration now;
  late bool stuck;
  late List<_Question> asked;
  late ServerWatch watch;
  setUp(() {
    (now, stuck, asked) = (Duration.zero, true, []);
    watch = ServerWatch(
      '/x',
      7,
      _patience,
      uptime: () => now,
      stuck: (pid) => pid == 7 && stuck,
      ask: (path) {
        asked.add(_Question());
        return asked.last;
      },
    );
  });

  void looks(int count) {
    for (var i = 0; i < count; i++) {
      now += kServerLook;
      watch.look();
    }
  }

  test('a window that runs asks nothing', () {
    looks(1);
    expect(watch.beat(), Duration.zero);
    looks(1);
    expect(asked, isEmpty);
  });

  test('the time of a stuck server without an answer counts, once', () {
    looks(10);
    expect(asked, hasLength(1));
    // Asked at 500 ms, now 2500 ms.
    expect(watch.beat(), const Duration(seconds: 2));
    expect(asked.single.closed, isTrue);
    expect(watch.beat(), Duration.zero);
  });

  test('an answer at the first look counts nothing', () {
    looks(2);
    for (var i = 0; i < 5; i++) {
      asked.last.answered = true;
      looks(1);
    }
    expect(asked, hasLength(6));
    expect(watch.beat(), Duration.zero);
  });

  test('two long waits add up', () {
    looks(4);
    asked.last.answered = true;
    looks(4);
    // From 500 ms to 1250 ms, and from there to 2000 ms.
    expect(watch.beat(), const Duration(milliseconds: 1500));
  });

  test('a server that runs is slow, but not stuck', () {
    looks(4);
    stuck = false;
    looks(4);
    expect(watch.beat(), Duration.zero);
  });

  test('a real server that is stopped, seen from a frozen thread', () async {
    final path = '${tempFolder().path}/X7';
    final server = await Process.start('python3', ['-c', _mute, path]);
    addTearDown(() => server.kill(ProcessSignal.sigkill));
    await server.stdout.transform(utf8.decoder).first;
    expect(await serverPid(path), server.pid);
    final watcher = await ServerWatcher.start(path, server.pid, _patience);
    addTearDown(watcher.stop);
    watcher.beat();
    expect(await watcher.stuckSince(), Duration.zero);
    server.kill(ProcessSignal.sigstop);
    sleep(const Duration(milliseconds: 1500));
    final held = await watcher.stuckSince();
    expect(held.inMilliseconds, inInclusiveRange(300, 3000));
    expect(await watcher.stuckSince(), Duration.zero);
  });
}
