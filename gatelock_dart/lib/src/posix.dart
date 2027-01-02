/// The few calls to the C library that `dart:io` does not have.
///
/// All are leaf calls that never wait. Dart cannot read `errno` safely after
/// a call, so each says only whether it worked.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

const _writeOnly = 0x1;
const _readWrite = 0x2;
const _create = 0x40;
const _append = 0x400;
const _closeOnExec = 0x80000;
const int _exclusiveNoWait = 0x2 | 0x4;
const _unlock = 0x8;
const _atWorkingDir = -100;
const _emptyPath = 0x1000;
const _wantInode = 0x100;
const int _wantStamp = _wantInode | 0x40 | 0x200;
const _pollIn = 1;
const int _writeAndEnter = 0x2 | 0x1;
const _clockTicks = 2;

@Native<Int Function(Pointer<Uint8>, Int, VarArgs<(UnsignedInt,)>)>(
  symbol: 'open',
  isLeaf: true,
)
external int _open(Pointer<Uint8> path, int flags, int mode);

@Native<Long Function(Int, Pointer<Uint8>, Size)>(symbol: 'write', isLeaf: true)
external int _write(int fd, Pointer<Uint8> from, int size);

@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int _close(int fd);

@Native<Int Function(Int, Int)>(symbol: 'flock', isLeaf: true)
external int _flock(int fd, int operation);

@Native<Int Function(Int, Long)>(symbol: 'ftruncate', isLeaf: true)
external int _ftruncate(int fd, int length);

@Native<Long Function(Int, Long, Int)>(symbol: 'lseek', isLeaf: true)
external int _lseek(int fd, int offset, int whence);

@Native<Long Function(Int, Pointer<Uint8>, Size, Long)>(
  symbol: 'pread',
  isLeaf: true,
)
external int _pread(int fd, Pointer<Uint8> into, int size, int offset);

@Native<Long Function(Int, Pointer<Uint8>, Size, Long)>(
  symbol: 'pwrite',
  isLeaf: true,
)
external int _pwrite(int fd, Pointer<Uint8> from, int size, int offset);

@Native<Int Function(Int, Pointer<Uint8>, Int, UnsignedInt, Pointer<Uint8>)>(
  symbol: 'statx',
  isLeaf: true,
)
external int _statx(
  int dir,
  Pointer<Uint8> path,
  int flags,
  int mask,
  Pointer<Uint8> into,
);

@Native<Int Function(Pointer<Uint8>, Int)>(symbol: 'access', isLeaf: true)
external int _access(Pointer<Uint8> path, int mode);

@Native<Int Function(Int, UnsignedInt)>(symbol: 'pidfd_open', isLeaf: true)
external int _pidfdOpen(int pid, int flags);

@Native<Int Function(Pointer<Int32>, UnsignedLong, Int)>(
  symbol: 'poll',
  isLeaf: true,
)
external int _poll(Pointer<Int32> fds, int count, int timeout);

@Native<Long Function(Int)>(symbol: 'sysconf', isLeaf: true)
external int _sysconf(int name);

/// The user id of this process.
@Native<UnsignedInt Function()>(symbol: 'getuid', isLeaf: true)
external int userId();

/// The process that started this one.
@Native<Int Function()>(symbol: 'getppid', isLeaf: true)
external int parentPid();

/// How many clock ticks `/proc` counts in one second.
int clockTicksPerSecond() => _sysconf(_clockTicks);

Uint8List _text(String text) => Uint8List.fromList([...utf8.encode(text), 0]);

/// Whether files can be made in [directory].
bool canWriteIn(String directory) =>
    _access(_text(directory).address, _writeAndEnter) == 0;

/// Adds [text] at the end of [path], whoever else is adding to it.
///
/// `dart:io` seeks to the end and then writes, which can put one writer's line
/// over another's. This is `O_APPEND`, as Python's mode "a".
bool appendTo(String path, String text) {
  const flags = _writeOnly | _create | _append | _closeOnExec;
  final fd = _open(_text(path).address, flags, 0x1b6);
  if (fd < 0) return false;
  final bytes = utf8.encode(text);
  final written = _write(fd, bytes.address, bytes.length);
  _close(fd);
  return written == bytes.length;
}

/// Names the state of the file [path]: another text once it was written, grew
/// or was replaced. Empty when there is none, null when the kernel refused.
String? fileStamp(String path) {
  final all = Uint8List(256);
  final done = _statx(
    _atWorkingDir,
    _text(path).address,
    0,
    _wantStamp,
    all.address,
  );
  if (done != 0) return _isMissing(path) ? '' : null;
  final data = ByteData.sublistView(all);
  int whole(int at) => data.getUint64(at, Endian.host);
  // The change time in seconds and nanoseconds, the size, the inode.
  final part = data.getUint32(120, Endian.host);
  return '${whole(112)}.$part ${whole(40)} ${whole(32)}';
}

/// `errno` cannot be read, but `dart:io` tells a missing file from the rest.
bool _isMissing(String path) {
  try {
    File(path).lastModifiedSync();
  } on PathNotFoundException {
    return true;
  } on FileSystemException {
    return false;
  }
  return false;
}

/// One open file that this process may lock.
///
/// `File.lock` of Dart takes another kind of lock (`fcntl`), which the Python
/// lockers do not see; this one is the `flock` they use. The kernel drops it
/// when the process dies in any way.
class LockableFile {
  new _(this.path, this._fd);

  /// Opens [path] for reading and writing, or gives null.
  static LockableFile? open(String path, {bool create = false}) {
    final flags = _readWrite | _closeOnExec | (create ? _create : 0);
    final fd = _open(_text(path).address, flags, 0x1b6);
    return fd < 0 ? null : LockableFile._(path, fd);
  }

  /// The name it was opened by.
  final String path;
  int _fd;

  /// Takes the lock if nobody has it.
  bool tryLock() => _fd >= 0 && _flock(_fd, _exclusiveNoWait) == 0;

  /// Whether [path] still names this file and not a new one.
  bool get isStillNamed {
    final (here, there) = (Uint8List(256), Uint8List(256));
    final opened = _statx(
      _fd,
      _text('').address,
      _emptyPath,
      _wantInode,
      here.address,
    );
    final named = _statx(
      _atWorkingDir,
      _text(path).address,
      0,
      _wantInode,
      there.address,
    );
    if (opened != 0 || named != 0) return false;
    final (a, b) = (ByteData.sublistView(here), ByteData.sublistView(there));
    bool same(int at) => a.getUint32(at) == b.getUint32(at);
    // The inode (64 bits), then the device's two numbers.
    return same(32) && same(36) && same(136) && same(140);
  }

  /// All bytes, or null when they cannot be read.
  Uint8List? read() {
    final all = BytesBuilder();
    final part = Uint8List(4096);
    while (true) {
      final count = _pread(_fd, part.address, part.length, all.length);
      if (count < 0) return null;
      if (count == 0) return all.takeBytes();
      all.add(part.sublist(0, count));
    }
  }

  /// Empties the file and writes [text]; says if it worked.
  bool replace(String text) =>
      _ftruncate(_fd, 0) == 0 && _writeAt0(utf8.encode(text));

  /// Writes [text] over the old one, with spaces up to the old length.
  ///
  /// The file never gets shorter, so a reader sees the old document or the new
  /// one, never half of one.
  bool overwrite(String text) {
    final bytes = utf8.encode(text);
    final size = _lseek(_fd, 0, 2);
    if (size < 0) return false;
    final padded = bytes.length >= size
        ? bytes
        : (Uint8List(size)
            ..fillRange(0, size, 0x20)
            ..setAll(0, bytes));
    return _writeAt0(padded);
  }

  bool _writeAt0(Uint8List bytes) =>
      _pwrite(_fd, bytes.address, bytes.length, 0) == bytes.length;

  /// Lets go of the lock and the file.
  ///
  /// The lock is given back first: a process that starts at this moment has a
  /// copy of the file until its program runs, and a copy keeps the lock.
  void close() {
    if (_fd >= 0) {
      _flock(_fd, _unlock);
      _close(_fd);
    }
    _fd = -1;
  }
}

/// Watches a process until it ends; its number cannot be taken over.
class ProcessWatch {
  new _(this._fd);

  /// Watches [pid], or gives null when there is no such process.
  static ProcessWatch? open(int pid) {
    final fd = _pidfdOpen(pid, 0);
    return fd < 0 ? null : ProcessWatch._(fd);
  }

  int _fd;

  /// Whether the process has ended.
  bool get hasEnded {
    final ask = Int32List.fromList([_fd, _pollIn]);
    return _poll(ask.address, 1, 0) > 0;
  }

  /// Stops the watch.
  void close() {
    if (_fd >= 0) _close(_fd);
    _fd = -1;
  }
}
