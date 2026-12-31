import 'dart:io';

import 'package:freedays/freedays.dart';

/// Marks, gives back and reports free days; see `freedays --help`.
Future<void> main(List<String> arguments) async {
  exitCode = await runCli(arguments, FreeDays(), out: stdout, err: stderr);
}
