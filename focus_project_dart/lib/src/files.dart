import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const int _make = 0x2 | 0x40 | 0x80000; // O_RDWR, O_CREAT, O_CLOEXEC
const int _mustBeNew = 0x80; // O_EXCL
const int _lockNow = 0x2 | 0x4; // LOCK_EX, LOCK_NB
const int _forAll = 0x1b6; // 0666, cut by the umask
const int _forMe = 0x180; // 0600

@Native<Int Function(Pointer<Uint8>, Int, VarArgs<(UnsignedInt,)>)>(
  symbol: 'open',
  isLeaf: true,
)
external int _open(Pointer<Uint8> path, int flags, int mode);

@Native<Int Function(Int, Int)>(symbol: 'flock', isLeaf: true)
external int _flock(int fd, int operation);

@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int _close(int fd);

int _opened(String path, int flags, int mode) {
  final name = Uint8List.fromList([...utf8.encode(path), 0]);
  final fd = _open(name.address, flags, mode);
  return fd >= 0 ? fd : throw FileSystemException('cannot open', path);
}

/// Runs [body] with the lock of [path], which is made if it is not there.
///
/// It is flock(2), as the Python twin takes it: the locks of `dart:io` are of
/// another kind, and the two would not see each other.
Future<T> withLock<T>(String path, Future<T> Function() body) async {
  Directory(path).parent.createSync(recursive: true);
  final fd = _opened(path, _make, _forAll);
  try {
    while (_flock(fd, _lockNow) != 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return await body();
  } finally {
    _close(fd);
  }
}

/// Puts [text] in place of [file] in one step; only its owner can read it.
void replaceFile(File file, String text) {
  final name = Random.secure().nextInt(1 << 32).toRadixString(36);
  final temp = File('${file.path}.$name.tmp');
  _close(_opened(temp.path, _make | _mustBeNew, _forMe));
  try {
    temp
      ..writeAsStringSync(text, flush: true)
      ..renameSync(file.path);
  } on Object {
    if (temp.existsSync()) temp.deleteSync();
    rethrow;
  }
}

/// Adds [line] at the end of [file], and waits until the disk has it.
void appendLine(File file, String line) {
  file.parent.createSync(recursive: true);
  file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
}
