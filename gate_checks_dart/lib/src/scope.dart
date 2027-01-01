import 'dart:io';

import 'package:gate_checks/src/lines.dart';

/// Fails when the pre-commit config of a subproject no longer names its own
/// folder: then no hook has a file to check, and all of them pass.
///
/// [home] is the checkout of utils; the launcher gives it in `UTILS_HOME`.
int runSubprojectScope(List<String> args, {StringSink? err, String? home}) {
  final report = err ?? stderr;
  if (args.length != 1) {
    report.writeln('Usage: check_subproject_scope.sh <subproject>');
    return 1;
  }
  final subproject = args.single;
  final root = home ?? Platform.environment['UTILS_HOME'] ?? '.';
  final config = '$root/$subproject/.pre-commit-config.yaml';
  if (!FileSystemEntity.isFileSync(config)) {
    report
      ..writeln('Error: $subproject/.pre-commit-config.yaml is missing.')
      ..writeln(
        "       Every hook scoped to '^$subproject/' would silently pass.",
      );
    return 1;
  }
  if (linesOf(config).contains('files: ^$subproject/')) return 0;
  report
    ..writeln("Error: $config does not scope itself to '^$subproject/'.")
    ..writeln(
      '       Hooks would run over the whole monorepo, or over nothing.',
    );
  return 1;
}
