/// Fetches a Google ID token of this project's Web client, for link_google.
///
///     dart run tool/google_id_token.dart --client-id ID \
///       --client-secret SECRET --port 8765 --output token.txt
library;

import 'dart:io';

// ignore: implementation_imports
import 'package:crdt_sync/src/io_private_file.dart';

import 'src/run_tool.dart';
import 'src/tool_env.dart';

Future<int> run(List<String> args, ToolEnv env) async {
  final parser = consentParser(
    port: 0,
    portHelp:
        'Fixed loopback port of the redirect; a Web client needs the '
        'registered one. 0 takes a free one (Desktop clients only).',
  )..addOption('output', help: 'Write the token here, mode 0600.');
  final options = parseArgs(
    parser,
    args,
    'Fetch a Google ID token for this project.',
    env,
    required: consentRequired,
  );
  if (options == null) return toolExitCode;
  return reportFailure(env, () async {
    final token = await fetchIdTokenFor(env, options);
    final output = options.option('output');
    if (output == null) {
      env.say(token);
      return 0;
    }
    await writePrivateFile(File(output), token);
    env
      ..say('  PASS  id_token written to $output')
      ..say('Now link it:')
      ..say(
        '    dart run tool/link_google.dart --google-id-token-file $output',
      );
    return 0;
  });
}

Future<void> main(List<String> args) => runTool((env) => run(args, env));
