/// A copy of the sync login on shared storage, so a reinstall comes back
/// signed in.
///
/// The Keystore-backed secure storage is wiped with the app's data on
/// uninstall, taking the Firebase refresh token and the E2E passphrase with
/// it: every reinstall then needed a Google sign-in tap plus the passphrase
/// typed by hand. This mirrors those entries into one JSON file that outlives
/// the uninstall, the way workout_app mirrors its sync token.
///
/// The file is shared by every app on the phone (they all sign in to the same
/// Firebase account and use the same passphrase), so a freshly installed app
/// that was never signed in here comes back signed in too.
///
/// Exposure trade-off, accepted by design: the entries move from
/// Keystore-only secrecy to plaintext on external storage. Anything holding
/// all-files access on the phone, or a PC the phone is plugged into, can read
/// the refresh token (full access to kuhy's synced data) and the passphrase
/// (decrypts it). Turn it off with `LoginMirror.directory = null`.
///
/// Rules, from workout_app's backup: the Keystore wins while it holds a value
/// (a restore never overwrites it); a missing value is restored from the
/// file; the file is only ever written with a non-empty value and is only
/// emptied by an explicit disconnect.
library;

import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the login file lives, and the switch for it.
abstract final class LoginMirror {
  /// The directory holding `login.json`; null turns the mirror off.
  ///
  /// Defaults to `/sdcard/kuhy-sync` on Android and off elsewhere. The app
  /// needs MANAGE_EXTERNAL_STORAGE in its manifest and the grant. A fresh
  /// install has none, so grant it with
  /// `adb shell appops set PACKAGE MANAGE_EXTERNAL_STORAGE allow` or from
  /// Settings. Without it every call here logs and does nothing.
  static String? directory = Platform.isAndroid ? '/sdcard/kuhy-sync' : null;

  /// The file name inside [directory].
  static const String fileName = 'login.json';
}

/// Keystore keys that make up the login: the account marker, the Firebase
/// session (refresh token) and the E2E passphrase.
const List<String> kMirroredLoginKeys = [
  kFirebaseAccountKey,
  SecureCredentialStore.defaultKey,
  kE2ePassphraseStorageKey,
];

/// What [syncLoginMirror] did.
enum LoginMirrorResult {
  /// The mirror is off (not Android, or `directory` is null).
  disabled,

  /// Keystore and file agree, or the file was brought up to date.
  synced,

  /// At least one missing keystore entry was restored from the file.
  restored,

  /// The file could not be read or written (no storage permission?).
  unavailable,
}

File? _file() {
  final dir = LoginMirror.directory;
  return dir == null ? null : File('$dir/${LoginMirror.fileName}');
}

Map<String, String> _read(File file) {
  if (!file.existsSync()) return {};
  final body = jsonDecode(file.readAsStringSync());
  if (body is! Map<String, dynamic>) return {};
  final entries = body['entries'];
  if (entries is! Map<String, dynamic>) return {};
  return {
    for (final e in entries.entries)
      if (e.value is String && (e.value as String).isNotEmpty)
        e.key: e.value as String,
  };
}

void _write(File file, Map<String, String> entries) {
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    const JsonEncoder.withIndent('  ')
        .convert({'version': 1, 'entries': entries}),
  );
}

/// Sets ([value] non-empty) or removes ([value] null) one entry in the file.
///
/// Never throws: a failed mirror must not break a sign-in. It is logged,
/// because a mirror that quietly stops working is only noticed on the
/// reinstall that needed it. Returns whether the file is now up to date.
bool mirrorLoginEntry(String key, String? value) {
  final file = _file();
  if (file == null) return false;
  try {
    final entries = _read(file);
    if (value == null || value.isEmpty) {
      if (entries.remove(key) == null) return true;
    } else {
      if (entries[key] == value) return true;
      entries[key] = value;
    }
    _write(file, entries);
    return true;
  } on Object catch (error, stackTrace) {
    log(
      'login mirror write failed (storage permission?); a reinstall will '
      'need a manual sign-in',
      level: 900,
      error: error,
      stackTrace: stackTrace,
    );
    return false;
  }
}

/// Brings Keystore and mirror file together; call before reading the login.
///
/// Keystore entries the file lacks or holds a different value for are written
/// to it (this is also how an app already signed in gets mirrored on its
/// first launch after the update). Keystore entries that are missing are
/// restored from the file -- except the session and account when the user
/// disconnected ([kSyncAccountOptOutKey]), so a disconnect sticks.
Future<LoginMirrorResult> syncLoginMirror({
  FlutterSecureStorage storage = const FlutterSecureStorage(),
}) async {
  final file = _file();
  if (file == null) return LoginMirrorResult.disabled;
  try {
    final mirrored = _read(file);
    final optedOut = await storage.read(key: kSyncAccountOptOutKey) != null;
    var restored = false;
    var changed = false;
    for (final key in kMirroredLoginKeys) {
      final held = await storage.read(key: key);
      if (held != null && held.isNotEmpty) {
        if (mirrored[key] != held) {
          mirrored[key] = held;
          changed = true;
        }
        continue;
      }
      final copy = mirrored[key];
      if (copy == null) continue;
      if (optedOut && key != kE2ePassphraseStorageKey) continue;
      await storage.write(key: key, value: copy);
      restored = true;
    }
    if (changed) _write(file, mirrored);
    return restored ? LoginMirrorResult.restored : LoginMirrorResult.synced;
  } on Object catch (error, stackTrace) {
    log(
      'login mirror unavailable (storage permission?); a reinstall will need '
      'a manual sign-in',
      level: 900,
      error: error,
      stackTrace: stackTrace,
    );
    return LoginMirrorResult.unavailable;
  }
}
