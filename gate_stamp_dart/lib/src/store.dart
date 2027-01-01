import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:gate_stamp/src/shell.dart';

const int _openFlags = 0x2 | 0x40 | 0x80000; // O_RDWR, O_CREAT, O_CLOEXEC
const int _lockNow = 0x2 | 0x4; // LOCK_EX, LOCK_NB

@Native<Int Function(Pointer<Uint8>, Int, VarArgs<(UnsignedInt,)>)>(
  symbol: 'open',
  isLeaf: true,
)
external int _open(Pointer<Uint8> path, int flags, int mode);

@Native<Int Function(Int, Int)>(symbol: 'flock', isLeaf: true)
external int _flock(int fd, int operation);

@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int _close(int fd);

/// The lock file of a record, taken with flock(2) as `flock` of the shell
/// does: the locks of `dart:io` are of another kind, and do not see it.
class RecordLock {
  RecordLock._(this._fd);

  /// Waits for the lock of [path].
  static Future<RecordLock> of(String path) async {
    final name = Uint8List.fromList([...utf8.encode('$path.lock'), 0]);
    final fd = _open(name.address, _openFlags, 0x1b6);
    if (fd < 0) {
      stderr.writeln('$scriptName: cannot open $path.lock');
      throw const Stop(1);
    }
    while (_flock(fd, _lockNow) != 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return RecordLock._(fd);
  }

  final int _fd;

  /// Gives the lock back.
  void release() => _close(_fd);
}

/// The records lie in the folder that all worktrees of a repo share: a tree
/// gated in one of them may be pushed from another.
String recordPath(String name) =>
    '${mustGit(['rev-parse', '--git-common-dir'])}/$name';

/// The lines of a record; none if it is not there.
List<String> recordLines(String path) {
  final file = File(path);
  if (!file.existsSync()) return [];
  final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
  final lines = text.split('\n');
  if (lines.last.isEmpty) lines.removeLast();
  return lines;
}

/// Puts [lines] in place of the record in one step.
void replaceRecord(String path, List<String> lines) {
  File('$path.tmp')
    ..writeAsStringSync(lines.map((line) => '$line\n').join())
    ..renameSync(path);
}
