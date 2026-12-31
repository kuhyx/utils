@TestOn('linux')
library;

import 'dart:async';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:gatelock/src/posix.dart';
import 'package:test/test.dart';

import 'fake_screen.dart';
import 'twin.dart';

void main() {
  late File file;
  late List<String> log;
  late FakeTimer timer;
  late void Function(Timer) body;
  var asked = 0;
  var lifted = 0;
  setUp(() {
    file = File('${tempFolder().path}/ledger');
    (log, timer) = ([], FakeTimer());
    asked = lifted = 0;
  });

  Future<void> look() async {
    if (timer.isActive) body(timer);
    await pumpEventQueue();
  }

  void watch(FutureOr<bool> Function() isDone, {void Function()? onCredit}) =>
      watchCredit(
        [file.path],
        isDone: () {
          asked++;
          return isDone();
        },
        onCredit: () {
          onCredit?.call();
          lifted++;
        },
        repeat: (pause, tick) {
          expect(pause, kCreditPoll);
          body = tick;
          return timer;
        },
        warn: log.add,
      );

  test('asks at the first look and then only after a change', () async {
    var done = false;
    watch(() => done);
    await look();
    await look();
    expect((asked, lifted), (1, 0));
    file.writeAsStringSync('a');
    await look();
    await look();
    expect((asked, lifted), (2, 0));
    // Of the same size, and replaced: the inode tells.
    done = true;
    File('${file.path}.new')
      ..writeAsStringSync('b')
      ..renameSync(file.path);
    await look();
    expect((asked, lifted, timer.isActive), (3, 1, false));
    expect(log, isEmpty);
  });

  test('whatever fails keeps the lock and is asked again', () async {
    var broken = true;
    watch(
      () => broken ? throw StateError('half a file') : true,
      onCredit: () => asked < 3 ? throw StateError('no window') : null,
    );
    await look();
    expect((lifted, timer.isActive), (0, true));
    expect(log.single, contains('half a file'));
    broken = false;
    await look();
    expect((lifted, timer.isActive), (0, true));
    expect(log.last, contains('no window'));
    await look();
    expect((lifted, timer.isActive), (1, false));
  });

  test('a slow answer is asked for once, and is late after the end', () async {
    final answer = Completer<bool>();
    watch(() => answer.future);
    await look();
    file.writeAsStringSync('a');
    await look();
    expect(asked, 1);
    timer.cancel();
    answer.complete(true);
    await pumpEventQueue();
    expect(lifted, 0);
  });

  test('a file that the kernel will not show keeps the lock', () async {
    file.writeAsStringSync('in the way');
    file = File('${file.path}/ledger');
    watch(() => true);
    await look();
    expect((asked, lifted), (0, 0));
    expect(log.single, startsWith('could not stat '));
  });

  test('needs a file and a pause', () {
    void start(List<String> paths, Duration poll) => watchCredit(
      paths,
      isDone: () => true,
      onCredit: () {},
      poll: poll,
    ).cancel();
    expect(() => start([], kCreditPoll), throwsArgumentError);
    expect(() => start(['a'], Duration.zero), throwsArgumentError);
    start(['a'], kCreditPoll);
  });

  test('a stamp names one state of a file', () {
    expect(fileStamp(file.path), '');
    file.writeAsStringSync('a');
    final one = fileStamp(file.path);
    expect(one, isNotEmpty);
    expect(fileStamp(file.path), one);
    file.writeAsStringSync('ab');
    expect(fileStamp(file.path), isNot(one));
  });
}
