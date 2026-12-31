import 'dart:io';

import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';

const _usage =
    'usage: rtdb-http-bridge --app APP --root ROOT --base URL [options] '
    '[-- COMMAND ...]\n'
    'The command starts the server when nothing listens on its port.\n';

Future<void> main(List<String> argv) async {
  if (argv.takeWhile((arg) => arg != '--').any({'-h', '--help'}.contains)) {
    stdout.writeln('$_usage\n${BridgeOptions.parser.usage}');
    return;
  }
  final BridgeOptions options;
  try {
    options = BridgeOptions.parse(argv);
  } on FormatException catch (error) {
    stderr.writeln('$_usage\nrtdb-http-bridge: error: ${error.message}');
    exitCode = 2;
    return;
  }
  await runBridge(options);
}
