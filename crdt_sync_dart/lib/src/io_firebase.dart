/// The one place a headless program learns how to reach Firebase: the shared
/// config file, the password file and one credential cache per app.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'firebase_client.dart';
import 'firebase_config.dart';
import 'firebase_credentials.dart';
import 'io_http.dart';
import 'io_private_file.dart';
import 'mirror_store.dart';
import 'remote_store.dart';

File _underConfig(String relative) {
  final home = Platform.environment['HOME'] ?? '';
  if (home.isEmpty) throw ConfigException('HOME is not set');
  return File('$home/.config/$relative');
}

/// `~/.config/crdt-sync/firebase.json`, shared by every app on this PC.
File defaultFirebaseConfigFile() => _underConfig('crdt-sync/firebase.json');

/// `~/.config/crdt-sync/password`: the sync account's password.
File defaultSyncPasswordFile() => _underConfig('crdt-sync/password');

/// Reads the shared config from [file], by default
/// [defaultFirebaseConfigFile].
///
/// Throws [ConfigException] naming the file and the field at fault.
Future<FirebaseConfig> loadFirebaseConfig({File? file}) async {
  final source = file ?? defaultFirebaseConfigFile();
  final String text;
  try {
    text = await source.readAsString();
  } on PathNotFoundException {
    throw ConfigException(
      '${source.path} does not exist; see utils/firebase/README.md',
    );
  } on FileSystemException catch (error) {
    throw ConfigException('${source.path} could not be read: $error');
  }
  return FirebaseConfig.parse(text, source: source.path);
}

/// Reads the sync account's password from [file], by default
/// [defaultSyncPasswordFile]. Trimmed: an editor may add a newline.
Future<String> readSyncPassword({File? file}) async {
  final source = file ?? defaultSyncPasswordFile();
  final String password;
  try {
    password = (await source.readAsString()).trim();
  } on FileSystemException catch (error) {
    throw ConfigException('${source.path} could not be read: $error');
  }
  if (password.isEmpty || password.contains('PASTE_')) {
    throw ConfigException(
      '${source.path} is empty or still holds the scaffold placeholder',
    );
  }
  return password;
}

/// A [FirebaseCredentialStore] in a JSON file that only this user can read.
///
/// A program that runs every minute is a new process each time: without the
/// file it would sign in again on every run.
class FileCredentialStore implements FirebaseCredentialStore {
  /// Keeps the credentials in [file].
  FileCredentialStore(this.file);

  final File file;

  /// Returns the stored credentials, or null for a missing or broken file:
  /// the next step is to sign in again, which repairs it.
  @override
  Future<FirebaseCredentials?> load() async {
    try {
      final json = jsonDecode(await file.readAsString());
      return FirebaseCredentials.fromJson(json as Map<String, dynamic>);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  Future<void> save(FirebaseCredentials credentials) =>
      writePrivateFile(file, jsonEncode(credentials.toJson()));

  @override
  Future<void> clear() async {
    try {
      await file.delete();
    } on PathNotFoundException {
      // Already gone.
    }
  }
}

/// The credential cache of [app], `~/.config/<app>/firebase_auth.json`.
///
/// One per app: they refresh on their own schedules, and one shared file
/// would be written by several processes at once.
FileCredentialStore credentialStoreFor(String app) =>
    FileCredentialStore(_underConfig('$app/firebase_auth.json'));

/// Returns a signed-in client for [app], such as `diet_guard`.
///
/// Reads the password only when [store] holds no session, so the usual run
/// signs in without a request. The other arguments replace the files in
/// `~/.config` and the network.
Future<FirebaseRestClient> firebaseClientForApp(
  String app, {
  FirebaseConfig? config,
  FirebaseCredentialStore? store,
  File? passwordFile,
  Duration timeout = const Duration(seconds: 15),
  http.Client? httpClient,
}) async {
  final resolved = config ?? await loadFirebaseConfig();
  final credentials = store ?? credentialStoreFor(app);
  final signedIn = await credentials.load() != null;
  return firebaseClientFor(
    config: resolved,
    store: credentials,
    password: signedIn ? null : await readSyncPassword(file: passwordFile),
    httpClient: httpClient ?? syncHttpClient(timeout: timeout),
  );
}

/// Like [firebaseClientForApp], and keeps [githubClient] in step as a mirror.
Future<MirrorStore> mirrorStoreForApp(
  String app,
  RemoteStore githubClient, {
  FirebaseConfig? config,
  FirebaseCredentialStore? store,
  File? passwordFile,
  Duration timeout = const Duration(seconds: 15),
  http.Client? httpClient,
}) async => MirrorStore(
  primary: await firebaseClientForApp(
    app,
    config: config,
    store: store,
    passwordFile: passwordFile,
    timeout: timeout,
    httpClient: httpClient,
  ),
  mirror: githubClient,
);
