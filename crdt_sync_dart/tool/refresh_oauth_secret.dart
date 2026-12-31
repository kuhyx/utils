/// Replaces the stored secret of the Web OAuth client and reseeds sessions.
///
/// For `invalid_client: The provided client secret is invalid`: someone
/// rotated the secret in the console. No API returns it, so a person copies
/// it there. The seed runs at once, so that a wrong paste fails here.
///
///     dart run tool/refresh_oauth_secret.dart --app <name> [--app <name>]
library;

import 'dart:io';

import 'package:args/args.dart';
// ignore: implementation_imports
import 'package:crdt_sync/src/io_private_file.dart';

import 'seed_session.dart' as seeder;
import 'src/run_tool.dart';
import 'src/seeded_apps.dart';
import 'src/tool_env.dart';

/// The Web client that every companion app names as its serverClientId.
const webClientId =
    '845446124781-prdoherj0v64vc6egvvcp3l0693khaur.apps.googleusercontent.com';
const _consoleUrl =
    'https://console.cloud.google.com/apis/credentials?project=kuhy-syncs';

/// Reads the secret: typed without echo, or from the clipboard when there is
/// no terminal, as the console's copy button put it there.
Future<String> _readSecret(ToolEnv env) async {
  if (stdin.hasTerminal) {
    env.say('2. Paste it here and press Enter (not shown):');
    stdin.echoMode = false;
    try {
      return stdin.readLineSync() ?? '';
    } finally {
      stdin.echoMode = true;
    }
  }
  env.say('2. Reading the secret from the clipboard.');
  try {
    final result = await Process.run('xclip', [
      '-o',
      '-selection',
      'clipboard',
    ]);
    if (result.exitCode == 0) return result.stdout as String;
  } on ProcessException {
    // No xclip: it may come through the pipe.
  }
  return stdin.readLineSync() ?? '';
}

Future<int> run(
  List<String> args,
  ToolEnv env, {
  Future<String> Function(ToolEnv env) readSecret = _readSecret,
}) async {
  final parser = ArgParser()
    ..addMultiOption('app', allowed: defaultApps, help: 'Repeatable.');
  const usage = 'refresh_oauth_secret.dart --app <name> [--app <name> ...]';
  final options = parseArgs(parser, args, usage, env, required: ['app']);
  if (options == null) return toolExitCode;
  env
    ..say('1. Under "OAuth 2.0 Client IDs" open the Web client (its id starts')
    ..say('   with ${webClientId.substring(0, 18)}) and copy its secret.');
  if (!await env.open(_consoleUrl)) env.say('   Open $_consoleUrl');
  final secret = (await readSecret(env)).replaceAll(RegExp(r'\s'), '');
  if (!RegExp(r'^GOCSPX-[A-Za-z0-9_-]{28}$').hasMatch(secret)) {
    env.say('error: that is not a Web client secret (GOCSPX-..., 35 chars)');
    return 1;
  }
  final file = env.config('crdt-sync/oauth_client_secret');
  await writePrivateFile(file, secret);
  env.say('3. Saved to ${file.path}. Pick the sync account in the browser.');
  return seeder.run([
    '--client-id=$webClientId',
    '--client-secret=$secret',
    for (final app in options.multiOption('app')) '--app=$app',
  ], env);
}

Future<void> main(List<String> args) => runTool((env) => run(args, env));
