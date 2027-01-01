import 'dart:io';

import 'package:gate_checks/src/lines.dart';

const String _name = 'check_no_crdt_sync_override.sh';
const List<String> _packages = [
  'crdt_sync',
  'sync_settings_ui',
  'google_account_token',
];

final RegExp _skipped = RegExp('^[$space]*(#|\$)');
final RegExp _overrides = RegExp('^dependency_overrides:[$space]*\$');
final RegExp _topKey = RegExp('^[^$space]');
final RegExp _path = RegExp('^[$space]+path:');

/// Fails when a pubspec still takes a package of utils from a local path: its
/// tests would be green against code that CI has never seen.
int runNoOverride(List<String> args, {StringSink? out, StringSink? err}) {
  final report = err ?? stderr;
  final packages = <String>[];
  final files = <String>[];
  for (var at = 0; at < args.length; at++) {
    switch (args[at]) {
      case '-h' || '--help':
        (out ?? stdout)
          ..writeln('Usage: $_name [-p package_name ...] [pubspec.yaml ...]')
          ..writeln(
            '  Fails when a pubspec overrides a utils git dependency with a '
            'local path.',
          )
          ..writeln('  Default packages checked: ${_packages.join(' ')}');
        return 0;
      case '-p':
        if (++at == args.length) {
          report.writeln('$_name: -p needs a package name');
          return 1;
        }
        packages.add(args[at]);
      case final file:
        files.add(file);
    }
  }
  var failed = false;
  for (final file in files.isEmpty ? ['pubspec.yaml'] : files) {
    if (!FileSystemEntity.isFileSync(file)) continue;
    final lines = linesOf(file);
    for (final package in packages.isEmpty ? _packages : packages) {
      if (!_hasOverride(lines, package)) continue;
      failed = true;
      report
        ..writeln(
          'Error: $file still has a local $package dependency_override.',
        )
        ..writeln(
          "       Remove it and bump the git 'ref:' to the released tag",
        )
        ..writeln('       before committing, or CI will build different code.');
    }
  }
  return failed ? 1 : 0;
}

/// Whether `dependency_overrides:` gives [package] a `path:`. Other keys have
/// a `path:` too, so it follows the blocks.
bool _hasOverride(List<String> lines, String package) {
  final key = RegExp('^[$space]+${RegExp.escape(package)}:[$space]*\$');
  var inOverrides = false;
  int? packageIndent;
  for (final line in lines) {
    if (_skipped.hasMatch(line)) continue;
    if (_overrides.hasMatch(line)) {
      inOverrides = true;
    } else if (_topKey.hasMatch(line)) {
      inOverrides = false;
      packageIndent = null;
    } else if (inOverrides) {
      final indent = line.length - line.replaceFirst(RegExp('^ +'), '').length;
      if (key.hasMatch(line)) {
        packageIndent = indent;
        continue;
      }
      // A key at the indent of the package, or above it, ends its block.
      if (packageIndent != null && indent <= packageIndent) {
        packageIndent = null;
      }
      if (packageIndent != null && _path.hasMatch(line)) return true;
    }
  }
  return false;
}
