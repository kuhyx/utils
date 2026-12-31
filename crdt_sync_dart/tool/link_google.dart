/// Links a Google identity to the sync account, which keeps its uid.
///
/// The security rules pin one uid. A Google sign-in that makes a new account
/// works, and then every read and write is denied. So this sends the session
/// of the existing account along, and fails unless the same uid comes back.
///
///     dart run tool/link_google.dart --google-id-token-file token.txt
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';

import 'src/run_tool.dart';
import 'src/tool_env.dart';

/// One line about [token]; throws unless Google issued it.
String describeGoogleToken(String token) {
  final Map<String, dynamic> claims;
  try {
    claims = jwtClaims(token);
  } on FormatException catch (error) {
    throw ToolError(
      'the --google-id-token value is wrong: ${error.message}. Is it the ID '
      'token, not an access token or an authorization code?',
    );
  }
  final issuer = '${claims['iss'] ?? ''}';
  if (issuer.replaceFirst('https://', '') != 'accounts.google.com') {
    throw ToolError("the token was issued by '$issuer', not Google");
  }
  return 'Google token for ${claims['email'] ?? '<no email claim>'} '
      '(aud=${claims['aud'] ?? '<no aud claim>'})';
}

/// Links the identity of [googleIdToken] to the account of [config].
Future<String> linkGoogle(
  ToolEnv env,
  FirebaseConfig config,
  String googleIdToken,
) async {
  final auth = env.provider(config.apiKey);
  await auth.signIn(
    email: config.email,
    password: await readSyncPassword(file: env.passwordFile),
  );
  final response = await env.client.post(
    Uri.parse(
      'https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp'
      '?key=${config.apiKey}',
    ),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({
      // The account to link onto. Without it the call may make a new one.
      'idToken': await auth.idToken(),
      'postBody': 'id_token=$googleIdToken&providerId=google.com',
      'requestUri': 'http://localhost',
      'returnSecureToken': true,
    }),
  );
  if (response.statusCode != 200) {
    throw ToolError(
      'Firebase rejected the link: HTTP ${response.statusCode} '
      '${response.body.trim()}',
    );
  }
  final uid = (jsonDecode(response.body) as Map<String, dynamic>)['localId'];
  if (uid is! String || uid.isEmpty) {
    throw ToolError('Firebase returned no localId');
  }
  if (uid != config.uid) {
    throw ToolError(
      "LINKED THE WRONG ACCOUNT: got uid '$uid', but the security rules pin "
      "'${config.uid}'. Every read and write would be denied. Unlink this "
      'Google identity in the Firebase console before retrying.',
    );
  }
  return uid;
}

Future<int> run(List<String> args, ToolEnv env) async {
  final parser = ArgParser()
    ..addOption('google-id-token', help: 'The Google ID token (JWT).')
    ..addOption('google-id-token-file', help: 'A file that holds it.');
  const usage = 'Link a Google identity to the sync account.';
  final options = parseArgs(parser, args, usage, env);
  if (options == null) return toolExitCode;
  final inline = options.option('google-id-token');
  final path = options.option('google-id-token-file');
  if ((inline == null) == (path == null)) {
    env.say('error: give one of --google-id-token, --google-id-token-file');
    return 2;
  }
  return reportFailure(env, () async {
    final String token;
    try {
      token = (inline ?? await File(path!).readAsString()).trim();
    } on FileSystemException catch (error) {
      throw ToolError('$path could not be read: ${error.message}');
    }
    if (token.isEmpty) throw ToolError('the Google ID token is empty');
    env.say('  ..  ${describeGoogleToken(token)}');
    final config = await env.firebaseConfig();
    env.say('  ..  linking onto ${config.email} (uid ${config.uid})');
    final uid = await linkGoogle(env, config, token);
    env
      ..say('  PASS  Google linked; uid unchanged ($uid)')
      ..say('Now check the setup:')
      ..say('    dart run tool/preflight_firebase.dart');
    return 0;
  });
}

Future<void> main(List<String> args) => runTool((env) => run(args, env));
