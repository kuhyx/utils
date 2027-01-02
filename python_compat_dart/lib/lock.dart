/// The file lock that Python and the shell take, for a port that runs beside
/// its twin.
///
/// A library of its own: it needs `dart:ffi`, which a web app has not.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

const int _openFlags = 0x2 | 0x40 | 0x80000; // O_RDWR, O_CREAT, O_CLOEXEC
const int _forAll = 0x1b6; // 0666, cut by the umask
const int _lockNow = 0x2 | 0x4; // LOCK_EX, LOCK_NB
const int _unlock = 0x8; // LOCK_UN

@Native<Int Function(Pointer<Uint8>, Int, VarArgs<(UnsignedInt,)>)>(
  symbol: 'open',
  isLeaf: true,
)
external int _open(Pointer<Uint8> path, int flags, int mode);

@Native<Int Function(Int, Int)>(symbol: 'flock', isLeaf: true)
external int _flock(int fd, int operation);

@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int _close(int fd);

/// An flock(2) lock: the locks of `dart:io` are of another kind, and the two
/// do not see each other.
class FileLock {
  FileLock._(this._fd);

  /// Waits for the lock of [path], which is made if it is not there; its
  /// folder must be. Throws a [FileSystemException] if it cannot be opened.
  static Future<FileLock> of(String path) async {
    final fd = _opened(path);
    while (_flock(fd, _lockNow) != 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return FileLock._(fd);
  }

  /// The lock of [path] as in [of]; null if someone else holds it.
  static FileLock? tryOf(String path) {
    final fd = _opened(path);
    if (_flock(fd, _lockNow) == 0) return FileLock._(fd);
    _close(fd);
    return null;
  }

  static int _opened(String path) {
    final name = Uint8List.fromList([...utf8.encode(path), 0]);
    final fd = _open(name.address, _openFlags, _forAll);
    if (fd < 0) throw FileSystemException('cannot open', path);
    return fd;
  }

  final int _fd;

  /// Gives the lock back.
  ///
  /// Closing is not enough: a child that is just being started still has a copy
  /// of the descriptor, and the lock lives as long as any copy.
  void release() {
    _flock(_fd, _unlock);
    _close(_fd);
  }
}

/// Runs [body] with the lock of [path], which is made with its folder if it is
/// not there.
Future<T> withLock<T>(String path, Future<T> Function() body) async {
  Directory(path).parent.createSync(recursive: true);
  final lock = await FileLock.of(path);
  try {
    return await body();
  } finally {
    lock.release();
  }
}
