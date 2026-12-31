import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:http/http.dart' as http;

/// A tool cannot go on; [message] says what to fix.
class ToolError implements Exception {
  ToolError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What the tools touch outside their own code, so that tests can replace it.
class ToolEnv {
  ToolEnv({
    http.Client? client,
    String? home,
    void Function(String line)? say,
    this.open = openDetached,
    this.sleep = Future<void>.delayed,
  }) : client = client ?? syncHttpClient(timeout: const Duration(seconds: 30)),
       home = home ?? Platform.environment['HOME']!,
       say = say ?? stdout.writeln;

  final http.Client client;
  final String home;
  final void Function(String line) say;

  /// Shows a URL in the browser; false when that is not possible.
  final Future<bool> Function(String url) open;
  final Future<void> Function(Duration delay) sleep;

  /// A file under `~/.config`.
  File config(String relative) => File('$home/.config/$relative');

  File get firebaseFile => config('crdt-sync/firebase.json');
  File get passwordFile => config('crdt-sync/password');

  Future<FirebaseConfig> firebaseConfig() =>
      loadFirebaseConfig(file: firebaseFile);

  /// The session file of [app].
  FileCredentialStore storeFor(String app) =>
      FileCredentialStore(config('$app/firebase_auth.json'));

  /// Signs in and refreshes with [store], by default one that forgets.
  FirebaseTokenProvider provider(
    String apiKey, [
    FirebaseCredentialStore? store,
  ]) => FirebaseTokenProvider(
    apiKey: apiKey,
    store: store ?? InMemoryCredentialStore(),
    httpClient: client,
  );
}

/// Opens [url] in a browser that outlives this process.
Future<bool> openDetached(String url) async {
  try {
    await Process.start('setsid', [
      'xdg-open',
      url,
    ], mode: ProcessStartMode.detached);
    return true;
  } on ProcessException {
    return false;
  }
}

/// The exit code of the last [parseArgs] that returned null.
int toolExitCode = 0;

/// Reads [args], and leaves with the usage text on `--help` (exit code 0) or
/// on a wrong argument (exit code 2).
///
/// Returns null when the tool must stop; its code is then [toolExitCode].
ArgResults? parseArgs(
  ArgParser parser,
  List<String> args,
  String usage,
  ToolEnv env, {
  List<String> required = const [],
}) {
  parser.addFlag('help', abbr: 'h', negatable: false, help: 'Show this text.');
  try {
    final result = parser.parse(args);
    if (result.flag('help')) {
      toolExitCode = 0;
      env.say('$usage\n\n${parser.usage}');
      return null;
    }
    for (final name in required) {
      if (!result.wasParsed(name)) {
        throw FormatException('--$name is required');
      }
    }
    return result;
  } on FormatException catch (error) {
    toolExitCode = 2;
    env.say('error: ${error.message}\n$usage\n\n${parser.usage}');
    return null;
  }
}

/// The claims of [token], not verified: for a good message or a comparison,
/// never to trust them. Firebase checks the signature.
Map<String, dynamic> jwtClaims(String token) {
  final parts = token.split('.');
  if (parts.length != 3) {
    throw FormatException(
      'not a JWT (expected three dot-separated parts, got ${parts.length})',
    );
  }
  final payload = base64Url.normalize(parts[1]);
  final claims = jsonDecode(utf8.decode(base64Url.decode(payload)));
  if (claims is! Map<String, dynamic>) {
    throw const FormatException('the payload is not a JSON object');
  }
  return claims;
}

/// The words of the errors a tool reports in one line, or null for a bug,
/// which must stay a stack trace.
String? toolErrorText(Object error) => switch (error) {
  ToolError(:final message) => message,
  ConfigException(:final message) => message,
  RemoteSyncError(:final message) => message,
  http.ClientException(:final message) => message,
  _ => null,
};
