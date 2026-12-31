/// The E2E key from the shared crdt-sync passphrase (the header is made on
/// first use).
library;

import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:rtdb_relay_dart/src/rtdb_client.dart';

/// crdt_sync's [RemoteStore], just enough for `unlockE2e`.
///
/// The header is one JSON string leaf, as the Flutter side writes it.
class HeaderStore implements RemoteStore {
  /// Reads and writes through [raw], a client without a sealer.
  new(this.raw);

  /// The client.
  final RtdbClient raw;

  /// Nothing: only the header is read through here.
  @override
  Future<List<String>> listDirectory(String path) async => const [];

  /// The header text, or null; another value comes back as JSON, so it is an
  /// unreadable header and never overwritten.
  @override
  Future<String?> getFileText(String path) async =>
      switch (await raw.get(path)) {
        null => null,
        final String text => text,
        final other => jsonEncode(other),
      };

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) => raw.put(path, text);

  /// Refused: the header is never deleted.
  @override
  Future<void> deleteFile(String path, {String message = ''}) =>
      throw UnsupportedError('the relay never deletes the e2e header');

  /// Always: a failing call throws on its own.
  @override
  Future<bool> canAccessRemote() async => true;

  /// Nothing: the client belongs to the caller.
  @override
  void close() {}
}

/// The key of the layout of [db] from [passphrase].
///
/// Throws an [E2eLockedError] without a passphrase, with a wrong one, or for
/// an unreadable header.
Future<E2eKey> unlockRelay(
  RtdbClient db,
  String passphrase, {
  Argon2Params params = Argon2Params.recommended,
}) async {
  if (passphrase.isEmpty) {
    throw E2eLockedError('no crdt-sync passphrase on this PC');
  }
  final e2e = E2eLayout.of(db.layout.base);
  try {
    return await unlockE2e(
      store: HeaderStore(db.raw()),
      pathPrefix: e2e.prefix,
      passphrase: passphrase,
      params: params,
      e2ePath: e2e.e2ePath,
    );
  } on E2eWrongPassphraseError {
    throw E2eLockedError('wrong sync passphrase');
  } on E2eHeaderError catch (error) {
    throw E2eLockedError(error.message);
  }
}
