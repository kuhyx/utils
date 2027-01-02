@TestOn('linux')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:python_compat/lock.dart';
import 'package:test/test.dart';

@Native<Int Function(Int)>(symbol: 'dup', isLeaf: true)
external int _dup(int fd);

@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int _close(int fd);

/// The descriptor of this process that has [path] open.
int _descriptorOf(String path) {
  for (var fd = 0; ; fd++) {
    final link = Link('/proc/self/fd/$fd');
    if (link.existsSync() && link.targetSync() == path) return fd;
  }
}

void main() {
  late Directory temp;
  late String path;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('lock');
    path = '${temp.path}/lock';
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('a lock that is held is not taken, a free one is', () {
    final first = FileLock.tryOf(path)!;
    expect(FileLock.tryOf(path), isNull);
    first.release();
    final again = FileLock.tryOf(path);
    expect(again, isNotNull);
    again!.release();
  });

  test('it is free after the release though a child has a copy of it', () {
    final lock = FileLock.tryOf(path)!;
    final copy = _dup(_descriptorOf(path));
    addTearDown(() => _close(copy));
    lock.release();
    final again = FileLock.tryOf(path);
    expect(again, isNotNull);
    again!.release();
  });

  test('flock(1) sees it too', () {
    int others() => Process.runSync('flock', ['-n', path, 'true']).exitCode;
    final lock = FileLock.tryOf(path)!;
    expect(others(), isNot(0));
    lock.release();
    expect(others(), 0);
  });

  test('who waits gets it when it is free', () async {
    final first = FileLock.tryOf(path)!;
    final order = <String>[];
    final second = withLock(path, () async => order.add('second'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    order.add('first');
    first.release();
    await second;
    expect(order, ['first', 'second']);
  });

  test('a folder that is not there is an error', () {
    expect(
      () => FileLock.tryOf('${temp.path}/no/lock'),
      throwsA(isA<FileSystemException>()),
    );
  });
}
