/// The sign-in, the key and the client, built once at the start.
library;

import 'package:crdt_sync/crdt_sync.dart'
    show FirebaseCredentialStore, SecureCredentialStore;
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show LoginMirrorResult, syncLoginMirror;
import 'package:google_account_token/google_account_token.dart' as google;
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:relay_http_flutter/src/relay_http_client.dart';
import 'package:rtdb_relay/rtdb_relay.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _asked = 'relay_http.asked_for_files';

/// Copies the login that the owner's apps share on the phone, if this app has
/// none. Android opens that file only to an app with "All files access", so
/// the first start asks for it once. Never throws: the sign-in button is
/// there for the rest.
Future<void> takeSharedLogin(
  SharedPreferences prefs, {
  Future<LoginMirrorResult> Function() mirror = syncLoginMirror,
}) async {
  if (await mirror() != LoginMirrorResult.unavailable) return;
  if (prefs.getBool(_asked) ?? false) return;
  await prefs.setBool(_asked, true);
  final answer = await Permission.manageExternalStorage.request();
  if (answer.isGranted) await mirror();
}

/// What stands between the phone and the server on the PC.
class RelayDoor {
  /// Creates the door.
  const new({
    required this.config,
    required this.auth,
    required this.gate,
    required this.client,
  });

  /// Builds the real one for the nodes under [base], e.g. `pacmangui/v1`: the
  /// same as `--root` of the bridge. The tests give [store] and [web].
  static Future<RelayDoor> open(
    RelayFirebaseConfig config, {
    required String base,
    FirebaseCredentialStore? store,
    http.Client? web,
  }) async {
    await takeSharedLogin(await SharedPreferences.getInstance());
    final auth = RelayAuth(
      config: config,
      googleToken: google.googleIdToken,
      // The key under which the shared login arrives.
      store: store ?? secureCredentialStore(SecureCredentialStore.defaultKey),
      httpClient: web,
    );
    final rtdb = RtdbClient(
      layout: relayHttpLayout(base),
      databaseUrl: config.databaseUrl,
      idToken: auth.idToken,
      httpClient: web,
      sealRequired: true,
    );
    return RelayDoor(
      config: config,
      auth: auth,
      gate: E2eGate(client: rtdb),
      client: RelayHttpClient(client: rtdb),
    );
  }

  /// The database this build talks to.
  final RelayFirebaseConfig config;

  /// The sign-in.
  final RelayAuth auth;

  /// Opens the key that every request is sealed with.
  final E2eGate gate;

  /// Reaches the server on the PC once [gate] is open.
  final RelayHttpClient client;

  /// Whether this build knows its database at all.
  bool get isConfigured =>
      config.apiKey.isNotEmpty &&
      config.databaseUrl.isNotEmpty &&
      config.syncUid.isNotEmpty;
}
