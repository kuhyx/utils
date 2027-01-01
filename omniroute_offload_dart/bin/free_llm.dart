import 'dart:io';

import 'package:omniroute_offload/omniroute_offload.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runAsk(arguments, piped: stdin.hasTerminal ? null : stdin);
}
