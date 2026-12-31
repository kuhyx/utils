/// E2E state on disk, for programs that start anew on every run.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'e2e_open.dart';
import 'io_private_file.dart';

File _file(Directory stateDir, String oldPrefix, String suffix) {
  final slug = '${sha256.convert(utf8.encode(oldPrefix))}'.substring(0, 16);
  return File('${stateDir.path}/e2e-$slug.$suffix');
}

/// Keeps the derived key in [stateDir], readable only by this user, so that
/// Argon2id runs once per PC. It is as secret as the password file it comes
/// from.
E2eKeyCache fileE2eKeyCache(Directory stateDir, String oldPrefix) {
  final file = _file(stateDir, oldPrefix, 'key');
  return E2eKeyCache(
    read: () async {
      if (!file.existsSync()) return null;
      final hex = (await file.readAsString()).trim();
      if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hex)) return null;
      return [
        for (var i = 0; i < hex.length; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ];
    },
    write: (bytes) => writePrivateFile(
      file,
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
    ),
  );
}

/// Keeps in [stateDir] which state of the old prefix was copied last.
E2eCopyMemo fileE2eCopyMemo(Directory stateDir, String oldPrefix) {
  final file = _file(stateDir, oldPrefix, 'copied');
  return E2eCopyMemo(
    read: () async => file.existsSync() ? await file.readAsString() : null,
    write: (fingerprint) async {
      await stateDir.create(recursive: true);
      await file.writeAsString(fingerprint, flush: true);
    },
  );
}
