@TestOn('linux')
library;

import 'dart:io';

import 'package:python_compat/lock.dart';
import 'package:test/test.dart';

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
