/// Clears the old plaintext prefix of an app once its E2E copy is verified.
///
/// A dry run by default. Use `--apply` only when every device runs a build
/// that encrypts.
///
///     dart run tool/e2e_cleanup.dart todo-sync/notes --app todo [--apply]
library;

import 'package:args/args.dart';
import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';

import 'src/run_tool.dart';
import 'src/tool_env.dart';

/// Clears or lists [oldPrefix] in [store]; returns the exit code.
Future<int> cleanUp(
  ToolEnv env,
  RemoteStore store,
  String oldPrefix,
  String passphrase, {
  required bool apply,
}) async {
  final List<String> paths;
  try {
    paths = await clearPlaintextPrefix(
      store: store,
      oldPrefix: oldPrefix,
      passphrase: passphrase,
      apply: apply,
    );
  } on E2eLockedError catch (error) {
    env.say('refused: ${error.message}');
    return 1;
  }
  final verb = apply ? 'deleted' : 'would delete';
  env.say('$verb ${paths.length} plaintext blob(s) under /$oldPrefix');
  for (final path in paths) {
    env.say('  $path');
  }
  return 0;
}

Future<int> run(List<String> args, ToolEnv env) async {
  final parser = ArgParser()
    ..addOption('app', help: 'The app whose session is used.')
    ..addFlag('apply', negatable: false, help: 'Delete; else only list.');
  const usage = 'e2e_cleanup.dart <old prefix> --app <name> [--apply]';
  final options = parseArgs(parser, args, usage, env, required: ['app']);
  if (options == null) return toolExitCode;
  if (options.rest.length != 1) {
    env.say('usage: $usage');
    return 2;
  }
  return reportFailure(env, () async {
    final app = options.option('app')!;
    final client = await firebaseClientForApp(
      app,
      config: await env.firebaseConfig(),
      store: env.storeFor(app),
      passwordFile: env.passwordFile,
      httpClient: env.client,
    );
    return cleanUp(
      env,
      client,
      options.rest.single,
      await readSyncPassword(file: env.passwordFile),
      apply: options.flag('apply'),
    );
  });
}

Future<void> main(List<String> args) => runTool((env) => run(args, env));
