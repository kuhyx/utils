/// Registers the Desktop OAuth client. No API does that, so one step in the
/// console stays manual; this feeds the form, picks up the JSON, stores it at
/// `~/.config/crdt-sync/desktop_client.json` (0600) and verifies it.
///
///     dart run tool/register_desktop_client.dart [--verify-only | --dry-run]
library;

import 'dart:io';

import 'package:args/args.dart';

import 'src/desktop_client.dart';
import 'src/run_tool.dart';
import 'src/tool_env.dart';
import 'verify_desktop_client.dart' as checker;

const consoleUrl =
    'https://console.cloud.google.com/auth/clients?project=$projectId'
    '&authuser=321krzychu@gmail.com';
const _name = 'crdt-sync desktop/android PKCE';

/// Copies [text] to the clipboard if there is one, and always prints it.
Future<void> _clip(ToolEnv env, String text) async {
  env.say('   $text');
  try {
    final process = await Process.start('xclip', ['-selection', 'clipboard']);
    process.stdin.write(text);
    await process.stdin.close();
    await process.exitCode;
  } on IOException {
    // No xclip or no display: the printed text is enough.
  }
}

Future<void> _pause(ToolEnv env) async {
  if (stdin.hasTerminal) {
    env.say('   ...press Enter once pasted');
    stdin.readLineSync();
  } else {
    await env.sleep(const Duration(seconds: 12));
  }
}

/// Waits for the JSON in [downloads] and stores it.
Future<void> pickUp(
  ToolEnv env,
  Directory downloads,
  DateTime since, {
  Duration wait = const Duration(minutes: 15),
}) async {
  final found = await waitForClientJson(
    env,
    downloads,
    since,
    attempts: wait.inSeconds ~/ pollDelay.inSeconds + 1,
  );
  if (found == null) {
    throw ToolError('no Desktop client JSON appeared in ${downloads.path}');
  }
  await storeClient(found, clientFile(env));
  env.say('  PASS  stored at ${clientFile(env).path} (mode 600)');
}

/// Repeats the free checks: Google needs minutes to know a new client.
Future<void> waitUntilAccepted(ToolEnv env, {int tries = 12}) async {
  final client = await loadClient(env);
  for (var attempt = 1; ; attempt++) {
    try {
      return await checker.probe(env, client);
    } on ToolError {
      if (attempt == tries) {
        throw ToolError('client still not accepted; rerun with --verify-only');
      }
      env.say('   probe $attempt/$tries failed; a new client needs minutes');
      await env.sleep(const Duration(seconds: 30));
    }
  }
}

Future<int> run(List<String> args, ToolEnv env) async {
  final parser = ArgParser()
    ..addFlag('verify-only', negatable: false, help: 'Skip the registration.')
    ..addFlag('dry-run', negatable: false, help: 'Print the plan only.');
  const usage = 'Register the Desktop OAuth client, then verify it.';
  final options = parseArgs(parser, args, usage, env);
  if (options == null) return toolExitCode;
  if (options.flag('dry-run')) {
    env
      ..say('Dry run: nothing is opened, copied or written')
      ..say('   page:      $consoleUrl')
      ..say('   type:      Desktop app')
      ..say('   name:      $_name')
      ..say('   stores at: ${clientFile(env).path} (mode 600)');
    return 0;
  }
  if (options.flag('verify-only')) return checker.run([], env);
  final code = await reportFailure(env, () async {
    // File times may have whole seconds only.
    final since = DateTime.now().subtract(const Duration(seconds: 1));
    env.say('==> Create ONE Desktop OAuth client in project $projectId');
    if (!await env.open(consoleUrl)) env.say('   open: $consoleUrl');
    env.say("   Click '+ CREATE CLIENT'. Application type (paste or pick):");
    await _clip(env, 'Desktop app');
    await _pause(env);
    env.say("   Field 'Name':");
    await _clip(env, _name);
    await _pause(env);
    env
      ..say('   Click CREATE, then DOWNLOAD JSON (the secret shows once).')
      ..say('   Leave the existing Web and Android clients alone.');
    await pickUp(env, Directory('${env.home}/Downloads'), since);
    await waitUntilAccepted(env);
    return 0;
  });
  if (code != 0) return code;
  env.say('==> Tap Allow on the consent page of the sync account.');
  return checker.run(['--skip-probe'], env);
}

Future<void> main(List<String> args) => runTool((env) => run(args, env));
