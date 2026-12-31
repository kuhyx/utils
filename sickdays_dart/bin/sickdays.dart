import 'dart:io';

import 'package:sickdays/sickdays.dart';

/// Marks, removes and lists sick days; see `sickdays --help`.
Future<void> main(List<String> arguments) async {
  exitCode = await runCli(arguments, SickDays(), out: stdout, err: stderr);
}
