/// Checks `~/.config/crdt-sync` before anything relies on it. Reads only.
///
/// The cheap checks come first, and the first failure ends the run.
///
///     dart run tool/preflight_firebase.dart
library;

import 'dart:convert';

import 'package:args/args.dart';
import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';

import 'src/run_tool.dart';
import 'src/tool_env.dart';

/// The values look like what they claim to be.
///
/// [password] is the text of the file as it is: a newline at its end is the
/// most likely slip of a hand edit, and fails a sign-in without a reason.
void checkShapes(FirebaseConfig config, String password) {
  final url = config.databaseUrl;
  if (!url.startsWith('https://')) {
    throw ToolError("databaseUrl must start with https:// -- got '$url'");
  }
  if (url.endsWith('/')) {
    throw ToolError("databaseUrl must not end with '/' -- got '$url'");
  }
  if (!config.apiKey.startsWith('AIza')) {
    throw ToolError("apiKey does not start with 'AIza', as Web API keys do");
  }
  if (password != password.trim()) {
    throw ToolError(
      'the password file has leading/trailing whitespace (likely a newline)',
    );
  }
  if (!config.email.contains('@')) {
    throw ToolError(
      "email does not look like an address -- got '${config.email}'",
    );
  }
}

/// The URL names a real database, and that refuses an anonymous read.
Future<void> checkRulesDenyAnonymous(ToolEnv env, FirebaseConfig config) async {
  final url = config.databaseUrl;
  final response = await env.client.get(Uri.parse('$url/.json'));
  if (response.statusCode == 200) {
    throw ToolError(
      'UNAUTHENTICATED READ SUCCEEDED -- the database is world-readable. '
      'Publish database.rules.json first.',
    );
  }
  if (response.statusCode != 404) return;
  Object? body;
  try {
    body = jsonDecode(response.body);
  } on FormatException {
    body = null;
  }
  // A database in another region says so only in the body of its 404.
  final correct = body is Map ? body['correctUrl'] : null;
  throw ToolError(
    correct != null
        ? "databaseUrl is for the wrong region; use '$correct'"
        : '$url returned 404 -- no database lives there. Check the URL '
              'against Realtime Database > Data in the console.',
  );
}

/// The sign-in gives exactly the uid that the rules pin: any other uid signs
/// in fine and is then denied every read and write.
Future<void> checkUid(
  ToolEnv env,
  FirebaseConfig config,
  String password,
) async {
  final auth = env.provider(config.apiKey);
  await auth.signIn(email: config.email, password: password);
  final claims = jwtClaims(await auth.idToken());
  final uid = claims['user_id'] ?? claims['sub'];
  if (uid != config.uid) {
    throw ToolError(
      "signed in as uid '$uid' but the rules pin '${config.uid}' -- every "
      'read and write would be denied',
    );
  }
}

Future<int> run(List<String> args, ToolEnv env) async {
  const usage = 'Check ~/.config/crdt-sync. Reads only.';
  if (parseArgs(ArgParser(), args, usage, env) == null) return toolExitCode;
  return reportFailure(env, () async {
    final config = await env.firebaseConfig();
    env.say('  PASS  config complete, no placeholder left');
    final password = await readSyncPassword(file: env.passwordFile);
    env.say('  PASS  password present');
    checkShapes(config, await env.passwordFile.readAsString());
    env.say('  PASS  values well-formed');
    await checkRulesDenyAnonymous(env, config);
    env.say('  PASS  rules deny anonymous reads');
    await checkUid(env, config, password);
    env
      ..say('  PASS  sign-in uid matches rules')
      ..say('\nAll preflight checks passed.');
    return 0;
  });
}

Future<void> main(List<String> args) => runTool((env) => run(args, env));
