import 'dart:io';
import 'dart:math' show Random;

import 'package:freedays/src/pool/pool.dart';
import 'package:python_compat/python_compat.dart';

const int _keyBytes = 32;

/// The signed trail of every change to a pool.
///
/// No rule reads it. It answers "when did I take that day, and where", and
/// shows a line that was edited later. So a missing key gives an unsigned line,
/// and no fault here stops a change.
extension PoolAudit on DayPool {
  /// Appends one line about [action] on [day] by the device [actor].
  Future<void> recordEvent(
    String action,
    Day day, {
    required String actor,
    Map<String, Object?> more = const {},
  }) async {
    final entry = <String, Object?>{
      'action': action,
      'day': '$day',
      'actor': actor,
      ...more,
      'at': _isoOf(clock()),
    };
    final key = await _signingKey();
    entry['hmac'] = key == null ? null : rowSignature(entry, key);
    try {
      final trail = file('audit.jsonl');
      await trail.parent.create(recursive: true);
      await trail.writeAsString(
        '${pythonJsonEncode(entry, sortKeys: true)}\n',
        mode: FileMode.append,
      );
    } on FileSystemException catch (error) {
      log('could not append to the $kind audit trail: $error');
    }
  }

  /// Whether this pool signed [entry]; false also when the key is unreadable.
  Future<bool> isGenuine(Map<String, Object?> entry) async {
    final key = await _readKey();
    return key != null && rowIsGenuine(entry, key);
  }

  Future<List<int>?> _signingKey() async {
    final keyFile = file('hmac.key');
    if (!keyFile.existsSync()) {
      try {
        await _makeKey(keyFile);
      } on FileSystemException catch (error) {
        log('cannot write the $kind signing key: $error');
        return null;
      }
    }
    return await _readKey();
  }

  Future<void> _makeKey(File keyFile) async {
    await keyFile.parent.create(recursive: true);
    await keyFile.create(exclusive: true);
    // Closed to others before the key is in it.
    final chmod = await Process.run('chmod', ['600', keyFile.path]);
    if (chmod.exitCode != 0) {
      throw FileSystemException('chmod 600 failed: ${chmod.stderr}');
    }
    final random = Random.secure();
    await keyFile.writeAsBytes([
      for (var i = 0; i < _keyBytes; i++) random.nextInt(256),
    ], flush: true);
  }

  Future<List<int>?> _readKey() async {
    try {
      return _strip(await file('hmac.key').readAsBytes());
    } on FileSystemException catch (error) {
      log('cannot read the $kind signing key: $error');
      return null;
    }
  }
}

/// The key as the Python twin reads it, without white space at its ends.
///
/// A random key can start or end with such a byte. Both twins cut it, so both
/// make the same signature.
List<int> _strip(List<int> key) {
  bool isSpace(int byte) => byte == 32 || (byte >= 9 && byte <= 13);
  var start = 0;
  var end = key.length;
  while (start < end && isSpace(key[start])) {
    start++;
  }
  while (end > start && isSpace(key[end - 1])) {
    end--;
  }
  return key.sublist(start, end);
}

/// [moment] as Python's `datetime.now(tz=UTC).isoformat()` writes it.
String _isoOf(DateTime moment) {
  final utc = moment.toUtc();
  final seconds = utc.toIso8601String().substring(0, 19);
  final micros = utc.microsecondsSinceEpoch % 1000000;
  final part = micros == 0 ? '' : '.${'$micros'.padLeft(6, '0')}';
  return '$seconds$part+00:00';
}
