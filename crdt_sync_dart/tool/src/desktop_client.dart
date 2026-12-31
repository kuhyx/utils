/// The Desktop OAuth client: its JSON from the console, checked and stored.
///
/// Android and iOS clients download as the same `installed` object, so only a
/// `client_secret` with the `http://localhost` redirect marks a Desktop one.
library;

import 'dart:convert';
import 'dart:io';

// The one 0600 writer of the package; not part of its public API.
// ignore: implementation_imports
import 'package:crdt_sync/src/io_private_file.dart';

import 'oauth.dart';
import 'tool_env.dart';

const projectId = 'kuhy-syncs';
const pollDelay = Duration(seconds: 2);

/// Returns the Desktop client in [text], or throws what is wrong with it.
OAuthClient parseClientJson(String text) {
  final Object? document;
  try {
    document = jsonDecode(text);
  } on FormatException catch (error) {
    throw ToolError('not valid JSON: ${error.message}');
  }
  if (document is! Map<String, dynamic>) {
    throw ToolError('must contain a JSON object');
  }
  final installed = document['installed'];
  if (installed is! Map<String, dynamic>) {
    final found = document.keys.toList()..sort();
    throw ToolError("no 'installed' object (found $found); pick 'Desktop app'");
  }
  if (installed['project_id'] != projectId) {
    throw ToolError(
      "belongs to project '${installed['project_id']}', not '$projectId'",
    );
  }
  final id = '${installed['client_id'] ?? ''}';
  if (!id.endsWith('.apps.googleusercontent.com')) {
    throw ToolError("client_id '$id' is not a Google OAuth client id");
  }
  final secret = '${installed['client_secret'] ?? ''}';
  if (secret.isEmpty) {
    throw ToolError(
      'no client_secret: this is an Android/iOS client, not a Desktop app',
    );
  }
  final redirects = installed['redirect_uris'];
  if (redirects is! List || !redirects.contains('http://localhost')) {
    throw ToolError(
      'redirect_uris lacks http://localhost: not a Desktop app client',
    );
  }
  return OAuthClient(id, secret);
}

/// Returns the newest Desktop client JSON in [downloads] that is not older
/// than [since], and looks [attempts] times. Null when none came.
Future<File?> waitForClientJson(
  ToolEnv env,
  Directory downloads,
  DateTime since, {
  required int attempts,
}) async {
  final rejected = <String>{};
  for (var attempt = 0; attempt < attempts; attempt++) {
    if (attempt > 0) await env.sleep(pollDelay);
    final files = [
      if (downloads.existsSync())
        for (final file in downloads.listSync().whereType<File>())
          if (RegExp(
                r'^client_secret_.*\.json$',
              ).hasMatch(file.uri.pathSegments.last) &&
              !file.lastModifiedSync().isBefore(since))
            file,
    ]..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    for (final file in files) {
      try {
        parseClientJson(await file.readAsString());
        return file;
      } on ToolError catch (error) {
        final name = file.uri.pathSegments.last;
        if (rejected.add(name)) env.say('ignoring $name: $error');
      }
    }
  }
  return null;
}

/// Moves [source] to [target], readable only by this user.
Future<void> storeClient(File source, File target) async {
  await writePrivateFile(target, await source.readAsString());
  await source.delete();
}

/// The file the tools read the client from.
File clientFile(ToolEnv env) => env.config('crdt-sync/desktop_client.json');

/// Loads the stored client.
Future<OAuthClient> loadClient(ToolEnv env) async {
  final file = clientFile(env);
  try {
    return parseClientJson(await file.readAsString());
  } on FileSystemException catch (error) {
    throw ToolError(
      '${file.path} unreadable (${error.message}); '
      'run tool/register_desktop_client.dart',
    );
  }
}
