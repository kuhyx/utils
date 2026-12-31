/// Proves that Firebase accepts an ID token of the stored Desktop client.
///
/// The consent click is the one human step. No session is stored.
///
///     dart run tool/verify_desktop_client.dart
library;

import 'package:args/args.dart';

import 'src/client_probe.dart';
import 'src/desktop_client.dart';
import 'src/oauth.dart';
import 'src/run_tool.dart';
import 'src/tool_env.dart';

/// What to do about a known failure, or null.
String? hintFor(String message) {
  if (message.contains('audience mismatch')) {
    return 'Firebase does not trust this client yet: Firebase console > '
        'Authentication > Sign-in method > Google > Safelist client IDs from '
        'external projects, add the Desktop client id, then rerun.';
  }
  if (message.contains('wrong account')) {
    return 'Pick the sync account in the consent picker. Firebase may have '
        'created a stray user for the other account: check Authentication > '
        'Users.';
  }
  return null;
}

/// Runs the checks that need no click; throws what failed.
Future<void> probe(ToolEnv env, OAuthClient client) async {
  final results = await probeClient(env, client);
  for (final result in results) {
    env.say('  ${result.ok ? 'ok' : '!!'}  ${result.detail}');
  }
  final failed = results.where((result) => !result.ok);
  if (failed.isNotEmpty) {
    throw ToolError(failed.map((result) => result.detail).join('; '));
  }
}

/// Runs the consent flow and signs in to Firebase, in memory only.
Future<void> verify(
  ToolEnv env,
  OAuthClient client, {
  bool openBrowser = true,
}) async {
  final config = await env.firebaseConfig();
  final token = await fetchIdToken(
    env,
    client,
    pkce: true,
    loginHint: config.email,
    openBrowser: openBrowser,
  );
  String audience;
  try {
    audience = '${jwtClaims(token)['aud'] ?? '?'}';
  } on FormatException {
    audience = '?';
  }
  env.say('  ..  id_token audience: $audience');
  final email = await env
      .provider(config.apiKey)
      .signInWithGoogle(idToken: token, expectedUid: config.uid);
  env.say(
    '  PASS  Firebase accepted the Desktop client: uid ${config.uid}, $email',
  );
}

Future<int> run(List<String> args, ToolEnv env) async {
  final parser = ArgParser()
    ..addFlag('no-browser', negatable: false, help: 'Only print the URL.')
    ..addFlag('skip-probe', negatable: false, help: 'Skip the free checks.')
    ..addFlag('probe-only', negatable: false, help: 'Stop after them.');
  const usage = 'Check the stored Desktop OAuth client.';
  final options = parseArgs(parser, args, usage, env);
  if (options == null) return toolExitCode;
  try {
    // Read first, so that a broken config costs no click.
    await env.firebaseConfig();
    final client = await loadClient(env);
    if (!options.flag('skip-probe')) {
      await probe(env, client);
      if (options.flag('probe-only')) return 0;
    }
    await verify(env, client, openBrowser: !options.flag('no-browser'));
    return 0;
  } on Object catch (error) {
    final text = toolErrorText(error);
    if (text == null) rethrow;
    env.say('  FAIL  $text');
    if (hintFor(text) case final hint?) env.say('  ..    $hint');
    return 1;
  }
}

Future<void> main(List<String> args) => runTool((env) => run(args, env));
