/// The signature of the state files that the lock apps share.
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:gatelock/src/gate_log.dart';
import 'package:python_compat/python_compat.dart';

/// The key of all lockers: root owns it, mode 0600.
const String kHmacKeyPath = '/etc/workout-locker/hmac.key';

const _space = {0x20, 0x09, 0x0a, 0x0b, 0x0c, 0x0d};

/// Signs and checks state entries with the key in [keyFile].
///
/// Without a readable key nothing is signed and nothing is genuine.
class LogIntegrity {
  /// Uses [keyFile], or the shared key.
  new({File? keyFile, this.warn = warnOnStderr})
    : keyFile = keyFile ?? File(kHmacKeyPath);

  /// The key, read again for each entry.
  final File keyFile;

  /// Where a missing key is reported.
  final GateLog warn;

  /// The signature of [entry] without its `hmac`, or null without a key.
  String? sign(Map<String, Object?> entry) => switch (_key()) {
    null => null,
    final key => rowSignature(entry, key),
  };

  /// Whether the `hmac` of [entry] is genuine.
  bool verify(Map<String, Object?> entry) {
    if (entry['hmac'] is! String) return false;
    final key = _key();
    return key != null && rowIsGenuine(entry, key);
  }

  /// Writes a new key and returns it, or null when that fails.
  Uint8List? generate() {
    final random = Random.secure();
    final key = Uint8List.fromList([
      for (var i = 0; i < 32; i++) random.nextInt(256),
    ]);
    try {
      keyFile.parent.createSync(recursive: true);
      keyFile.writeAsBytesSync(key, flush: true);
    } on FileSystemException {
      warn('Cannot write HMAC key to ${keyFile.path}');
      return null;
    }
    return key;
  }

  /// Python strips the key, so a random one that ends in a space byte must
  /// lose it here too.
  List<int>? _key() {
    final Uint8List raw;
    try {
      raw = keyFile.readAsBytesSync();
    } on FileSystemException {
      warn('Cannot read HMAC key from ${keyFile.path}');
      return null;
    }
    var (start, end) = (0, raw.length);
    while (start < end && _space.contains(raw[start])) {
      start++;
    }
    while (end > start && _space.contains(raw[end - 1])) {
      end--;
    }
    return raw.sublist(start, end);
  }
}
