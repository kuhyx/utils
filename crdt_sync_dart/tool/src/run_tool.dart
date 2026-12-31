import 'dart:io';

import 'package:args/args.dart';

import 'oauth.dart';
import 'tool_env.dart';

/// Runs [body] with the real environment and sets the exit code.
Future<void> runTool(Future<int> Function(ToolEnv env) body) async {
  final env = ToolEnv();
  try {
    exitCode = await body(env);
  } finally {
    env.client.close();
  }
}

/// Runs [body], and reports an expected failure as one FAIL line and code 1.
Future<int> reportFailure(ToolEnv env, Future<int> Function() body) async {
  try {
    return await body();
  } on Object catch (error) {
    final text = toolErrorText(error);
    if (text == null) rethrow;
    env.say('  FAIL  $text');
    return 1;
  }
}

/// The options of every tool that shows the consent page of the Web client.
ArgParser consentParser({required int port, required String portHelp}) =>
    ArgParser()
      ..addOption('client-id', help: 'Web OAuth client id.')
      ..addOption('client-secret', help: 'Web OAuth client secret.')
      ..addFlag(
        'no-browser',
        negatable: false,
        help: 'Print the consent URL, open nothing.',
      )
      ..addOption('port', defaultsTo: '$port', help: portHelp);

const consentRequired = ['client-id', 'client-secret'];

/// Runs the consent flow from the options of [consentParser].
Future<String> fetchIdTokenFor(ToolEnv env, ArgResults args) {
  final port = int.tryParse(args.option('port')!);
  if (port == null) throw ToolError('--port must be a number');
  return fetchIdToken(
    env,
    OAuthClient(args.option('client-id')!, args.option('client-secret')!),
    port: port,
    openBrowser: !args.flag('no-browser'),
  );
}
