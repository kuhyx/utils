import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const int _make = 0x2 | 0x40 | 0x80000; // O_RDWR, O_CREAT, O_CLOEXEC
const int _mustBeNew = 0x80; // O_EXCL
const int _forMe = 0x180; // 0600

@Native<Int Function(Pointer<Uint8>, Int, VarArgs<(UnsignedInt,)>)>(
  symbol: 'open',
  isLeaf: true,
)
external int _open(Pointer<Uint8> path, int flags, int mode);

@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int _close(int fd);

int _opened(String path, int flags, int mode) {
  final name = Uint8List.fromList([...utf8.encode(path), 0]);
  final fd = _open(name.address, flags, mode);
  return fd >= 0 ? fd : throw FileSystemException('cannot open', path);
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
