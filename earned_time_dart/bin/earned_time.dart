import 'dart:io';

import 'package:earned_time/earned_time.dart';

/// `earned_time maturity [--json] [--day DAY]`: the verdict on every gate.
void main(List<String> arguments) {
  final home = Platform.environment['HOME'];
  if (home == null) {
    stderr.writeln('earned_time: HOME is not set');
    exitCode = 1;
    return;
  }
  exitCode = runCli(
    arguments,
    // No package reads focus projects in Dart yet: that is logged once.
    EarnedTime(focus: null),
    home: Directory(home),
    keyFile: File(integrityKeyPath),
    out: stdout,
    err: stderr,
  );
}
