/// Clears an app's old plaintext prefix once its encrypted copy is proven.
///
/// The migration never deletes the old prefix by itself: an old build may
/// still write there. Run this once every device runs an encrypting build.
library;

import 'e2e_blobs.dart';
import 'e2e_key.dart';
import 'e2e_migration.dart';
import 'remote_store.dart';

/// The encrypted copy cannot be opened, or does not hold everything yet.
class E2eLockedError implements Exception {
  E2eLockedError(this.message);

  final String message;

  @override
  String toString() => 'E2eLockedError: $message';
}

/// Returns the old paths to delete, and deletes them only with [apply].
///
/// Throws [E2eLockedError] for no header, a wrong passphrase, or a copy that
/// does not hold every old record yet. Never creates a header: a mistyped
/// passphrase must not lock the app for good.
Future<List<String>> clearPlaintextPrefix({
  required RemoteStore store,
  required String oldPrefix,
  required String passphrase,
  required bool apply,
}) async {
  final layout = E2eLayout.of(oldPrefix);
  final E2eKey? key;
  try {
    key = await unlockExistingE2e(
      store: store,
      passphrase: passphrase,
      e2ePath: layout.e2ePath,
    );
  } on E2eWrongPassphraseError {
    throw E2eLockedError('wrong crdt-sync passphrase');
  }
  if (key == null) {
    throw E2eLockedError(
      'no e2e header at ${layout.e2ePath}: nothing was migrated',
    );
  }
  // Listed before the check, so that only blobs the check saw are deleted.
  final blobs = await listBlobs(store, oldPrefix, strict: true);
  final missing = await unverifiedBlobs(
    store: store,
    key: key,
    fromPrefix: oldPrefix,
    layout: layout,
  );
  if (missing.isNotEmpty) {
    throw E2eLockedError('copy not verified for ${missing.join(', ')}');
  }
  final paths = [
    for (final rel in blobs.keys.toList()..sort()) '$oldPrefix/$rel',
  ];
  if (apply) {
    for (final path in paths) {
      await store.deleteFile(path, message: 'e2e: clear plaintext prefix');
    }
  }
  return paths;
}
