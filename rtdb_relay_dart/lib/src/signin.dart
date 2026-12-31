/// Signs a PC worker in: the settings, session and passphrase in `~/.config`.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:http/http.dart' as http;
import 'package:rtdb_relay_dart/src/layout.dart';
import 'package:rtdb_relay_dart/src/relay_http.dart';
import 'package:rtdb_relay_dart/src/rtdb_client.dart';

/// The worker cannot start: no settings, no sign-in or no passphrase.
class SetupError extends RtdbError {
  /// Creates the error.
  const new(super.message);

  @override
  String toString() => 'SetupError: $message';
}

/// The database, and the way to get a token for it.
class Endpoint {
  /// Creates the endpoint; [newHttp] replaces the network in a test.
  const new(this.url, this.idToken, {this.newHttp = relayHttpClient});

  /// The database URL.
  final String url;

  /// Gives a fresh token.
  final IdTokenSource idToken;

  /// Makes the HTTP client of each [client].
  final http.Client Function() newHttp;

  /// A client for [layout] that sends nothing there before it has a sealer.
  RtdbClient client(RelayLayout layout) => RtdbClient(
    layout: layout,
    databaseUrl: url,
    idToken: idToken,
    httpClient: newHttp(),
    sealRequired: true,
  );
}

/// Signs in with the session that crdt-sync's `seed_session` made for [app].
Future<Endpoint> connect(
  String app, {
  FirebaseConfig? config,
  FirebaseCredentialStore? store,
  http.Client Function() newHttp = relayHttpClient,
}) async {
  final FirebaseConfig settings;
  try {
    settings = config ?? await loadFirebaseConfig();
  } on ConfigException catch (error) {
    throw SetupError('no settings for the database (${error.message})');
  }
  final provider = FirebaseTokenProvider(
    apiKey: settings.apiKey,
    store: store ?? credentialStoreFor(app),
    httpClient: newHttp(),
  );
  if (!await provider.hasSession()) {
    throw SetupError(
      "no sign-in in ~/.config/$app: run crdt-sync's seed_session",
    );
  }
  return Endpoint(settings.databaseUrl, () async {
    try {
      return await provider.idToken();
    } on FirebaseAuthError catch (error) {
      throw RtdbError('the sign-in failed: ${error.message}');
    }
  }, newHttp: newHttp);
}

/// The passphrase that all synced apps of the owner share.
Future<String> readPassphrase({File? file}) async {
  final String text;
  try {
    text = await (file ?? defaultSyncPasswordFile()).readAsString();
  } on FileSystemException catch (error) {
    final why = error.osError?.message ?? error.message;
    throw SetupError('no passphrase for the sync ($why)');
  }
  if (text.trim().isEmpty) {
    throw const SetupError('the passphrase for the sync is empty');
  }
  return text.trim();
}
