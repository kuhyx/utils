/// Gives each app on this PC a Firebase session, by one Google sign-in.
///
/// Headless jobs cannot show a browser. This does it once, and stores the
/// refresh token that each app lives on from then. Not a service-account key:
/// that passes by the security rules.
///
///     dart run tool/seed_session.dart --client-id ID --client-secret SECRET \
///       [--app diet_guard --app wake_alarm]
library;

import 'package:crdt_sync/crdt_sync.dart';

import 'src/run_tool.dart';
import 'src/seeded_apps.dart';
import 'src/tool_env.dart';

/// Stores a session for each of [apps], then proves each with a real read.
///
/// Each app gets its own exchange: one shared session would be refreshed by
/// all of them and break. The reads come after all exchanges, as a later one
/// may end an earlier session. [working] receives the apps that passed.
Future<void> seedApps(
  ToolEnv env,
  FirebaseConfig config,
  String googleIdToken,
  List<String> apps,
  List<String> working,
) async {
  for (final app in apps) {
    final email = await env
        .provider(config.apiKey, env.storeFor(app))
        .signInWithGoogle(idToken: googleIdToken, expectedUid: config.uid);
    env.say('  ..  $app seeded as ${email ?? config.email}');
  }
  for (final app in apps) {
    // A new provider reads the session back from the file.
    final client = FirebaseRestClient(
      databaseUrl: config.databaseUrl,
      auth: env.provider(config.apiKey, env.storeFor(app)),
      httpClient: env.client,
    );
    try {
      await client.listDirectory('');
    } on RemoteSyncError catch (error) {
      throw ToolError(
        '$app was seeded but cannot read the database (${error.message}). '
        'Its session is not usable, so sync would keep failing silently.',
      );
    }
    working.add(app);
    env.say('  ..  $app verified: authenticated read succeeded');
  }
}

Future<int> run(List<String> args, ToolEnv env) async {
  final parser =
      consentParser(
        port: 8765,
        portHelp:
            'Loopback port of the redirect. Register http://localhost:<port> '
            'on the Web client, letter by letter.',
      )..addMultiOption(
        'app',
        // A closed list: a typo would seed a folder that no app reads.
        allowed: defaultApps,
        help: 'Seed only this app; repeatable. Default: all.',
      );
  final options = parseArgs(
    parser,
    args,
    'Reseed the desktop Firebase session of each app.',
    env,
    required: consentRequired,
  );
  if (options == null) return toolExitCode;
  final chosen = options.multiOption('app');
  final apps = chosen.isEmpty ? defaultApps : chosen;
  final working = <String>[];
  final code = await reportFailure(env, () async {
    final config = await env.firebaseConfig();
    env
      ..say('  ..  seeding ${apps.join(', ')}')
      ..say('  ..  expecting uid ${config.uid} (${config.email})');
    final token = await fetchIdTokenFor(env, options);
    await seedApps(env, config, token, apps, working);
    env.say('  PASS  ${working.length} desktop session(s) seeded and verified');
    return 0;
  });
  if (code != 0) {
    if (working.isNotEmpty) {
      env.say('  ..  already working: ${working.join(', ')}');
    }
    final left = apps.where((app) => !working.contains(app));
    env.say('  ..  rerun with: ${left.map((app) => '--app $app').join(' ')}');
  }
  return code;
}

Future<void> main(List<String> args) => runTool((env) => run(args, env));
