@TestOn('linux')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

@Native<Int Function(Int)>(symbol: 'dup', isLeaf: true)
external int _copyOf(int fd);

@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int _close(int fd);

/// The number that this process has for the open file [path].
int _numberOf(String path) => [
  for (final link in Directory('/proc/self/fd').listSync(followLinks: false))
    if (link is Link && _targetOf(link) == path)
      int.parse(link.uri.pathSegments.last),
].single;

String? _targetOf(Link link) {
  try {
    return link.targetSync();
  } on FileSystemException {
    // The one that listed the folder is closed by now.
    return null;
  }
}

void main() {
  test('close gives the lock back, also while a new process has a copy', () {
    final folder = Directory.systemTemp.createTempSync('lockable_file');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.resolveSymbolicLinksSync()}/a.lock';
    final first = LockableFile.open(path, create: true)!;
    expect(first.tryLock(), isTrue);
    final copy = _copyOf(_numberOf(path));
    addTearDown(() => _close(copy));
    final second = LockableFile.open(path)!;
    addTearDown(second.close);
    expect(second.tryLock(), isFalse);
    first.close();
    expect(second.tryLock(), isTrue);
  });
}
