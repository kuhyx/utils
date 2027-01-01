import 'dart:io';

import 'package:focus_project/focus_project.dart';

/// Pays the minutes of work into the ledger; exit code 1 if something failed.
Future<void> main() async {
  void say(String level, String message) => stderr.writeln('$level $message');
  final fine = await FocusProjects(log: (message) => say('WARNING', message))
      .harvest(
        onCredit: (message) => say('INFO', message),
        onError: (message) => say('ERROR', message),
      );
  exitCode = fine ? 0 : 1;
}
