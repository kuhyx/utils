import 'dart:convert';
import 'dart:io';

import 'package:gate_checks/src/lines.dart';

const String _name = 'check_no_gms_signin.sh';
const List<String> _banned = [
  'google_sign_in',
  'google_sign_in_android',
  'google_sign_in_ios',
];

/// Allowed while `google_sign_in_android` is absent: a web build uses them,
/// and they never reach an APK.
const List<String> _webOnly = [
  'google_sign_in_web',
  'google_sign_in_platform_interface',
  'google_identity_services_web',
];

/// Maven names of the sign-in stack, and its names in a version catalog.
/// Firebase (`com.google.gms:google-services`) and
/// `play-services-auth-api-phone` must not match.
final RegExp _gradle = RegExp(
  r'com\.google\.android\.gms:play-services-(auth|identity-credentials)'
  r'([^\-\p{L}\p{N}]|$)'
  r'|com\.google\.android\.libraries\.identity\.googleid'
  r'|androidx\.credentials:credentials-play-services-auth'
  '|name[$space]*=[$space]*"(play-services-auth'
  '|play-services-identity-credentials|credentials-play-services-auth'
  '|googleid)"',
  unicode: true,
);
final RegExp _comment = RegExp('^[$space]*(//|#|\\*|/\\*)');

/// Files that the Android build copies into an APK, one for each library that
/// is linked. The code itself is no proof: play-services-base names
/// GoogleSignInAccount without the sign-in library. play-services-fido
/// (passkeys) is allowed on purpose.
const List<String> _apkMarkers = [
  'googleid.properties',
  'play-services-auth.properties',
  'play-services-auth-base.properties',
  'play-services-auth-api-phone.properties',
  'play-services-auth-blockstore.properties',
  'play-services-identity-credentials.properties',
  'META-INF/androidx.credentials_credentials-play-services-auth.version',
];
const Set<String> _pruned = {
  'build',
  '.dart_tool',
  '.git',
  '.gradle',
  '.claude',
  'node_modules',
};

final RegExp _packagesKey = RegExp('^packages:[$space]*\$');
final RegExp _topKey = RegExp('^[^$space]');
final RegExp _packageKey = RegExp('^  ([A-Za-z0-9_]+):[$space]*\$');

/// Fails when a lock file, the gradle files next to it, or an APK has the
/// non-free sign-in of Google: 0 is clean, 1 is found, 2 is a wrong call.
int runNoGmsSignin(List<String> args, {StringSink? out, StringSink? err}) {
  final report = err ?? stderr;
  switch (args) {
    case ['-h' || '--help', ...]:
      (out ?? stdout)
        ..writeln('Usage: $_name [pubspec.lock | dir ...]')
        ..writeln('       $_name --apk app.apk')
        ..writeln(
          "  Fails when an app links Google's non-free sign-in (GMS auth).",
        );
      return 0;
    case ['--apk', final apk]:
      return _checkApk(apk, report);
    case ['--apk', ...]:
      report.writeln('Usage: $_name --apk app.apk');
      return 2;
    case [] when !FileSystemEntity.isFileSync('pubspec.lock'):
      return 0;
  }
  final given = args.isEmpty ? ['pubspec.lock'] : args;
  for (final path in given) {
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      report.writeln('Error: no such file or directory: $path');
      return 2;
    }
  }
  var failed = false;
  try {
    for (final path in given) {
      final locks = FileSystemEntity.isDirectorySync(path)
          ? _filesUnder(path, (name) => name == 'pubspec.lock')
          : [path];
      for (final lock in locks) {
        if (!_lockIsClean(lock, report)) failed = true;
      }
    }
  } on FileSystemException catch (error) {
    // What cannot be read has not been checked.
    report.writeln('Error: cannot read ${error.path}');
    return 2;
  }
  if (failed) _hint(report);
  return failed ? 1 : 0;
}

bool _lockIsClean(String lock, StringSink report) {
  final present = _packagesOf(linesOf(lock));
  final packages = [
    ..._banned.where(present.contains),
    if (present.contains('google_sign_in_android'))
      ..._webOnly.where(present.contains),
  ];
  final gradle = _gradleLines('${_parentOf(lock)}/android');
  if (packages.isNotEmpty) {
    report.writeln("Error: $lock links Google's non-free sign-in:");
    packages.map(_indented).forEach(report.writeln);
  }
  if (gradle.isNotEmpty) {
    report.writeln('Error: gradle names the GMS sign-in stack:');
    gradle.map(_indented).forEach(report.writeln);
  }
  return packages.isEmpty && gradle.isEmpty;
}

String _indented(String line) => '         $line';

Set<String> _packagesOf(List<String> lines) {
  final packages = <String>{};
  var inPackages = false;
  for (final line in lines) {
    if (_packagesKey.hasMatch(line)) {
      inPackages = true;
    } else if (_topKey.hasMatch(line)) {
      inPackages = false;
    } else if (inPackages) {
      final name = _packageKey.firstMatch(line)?.group(1);
      if (name != null) packages.add(name);
    }
  }
  return packages;
}

/// `file:line:text` of each line in the gradle files under [android] that
/// names the sign-in stack and is no comment.
List<String> _gradleLines(String android) => [
  if (FileSystemEntity.isDirectorySync(android))
    for (final file in _filesUnder(
      android,
      (name) =>
          name.startsWith('build.gradle') || name.endsWith('.versions.toml'),
    ))
      for (final (at, line) in linesOf(file).indexed)
        if (_gradle.hasMatch(line) && !_comment.hasMatch(line))
          '$file:${at + 1}:$line',
];

/// The real files under [dir] whose name [takes], in the order of `find`. It
/// goes into no build or tool folder, nor through a link below [dir].
Iterable<String> _filesUnder(
  String dir,
  bool Function(String name) takes,
) sync* {
  if (_pruned.contains(_nameOf(dir))) return;
  final entries = Directory(dir).listSync(followLinks: false);
  for (final entry in entries) {
    final name = entry.path.substring(entry.path.lastIndexOf('/') + 1);
    final path = dir.endsWith('/') ? '$dir$name' : '$dir/$name';
    if (entry is Directory) {
      yield* _filesUnder(path, takes);
    } else if (entry is File && takes(name) && !_pruned.contains(name)) {
      yield path;
    }
  }
}

String _nameOf(String path) =>
    path.replaceFirst(RegExp(r'/+$'), '').split('/').last;

/// `dirname`.
String _parentOf(String path) {
  final trimmed = path.replaceFirst(RegExp(r'(?<=.)/+$'), '');
  final slash = trimmed.lastIndexOf('/');
  if (slash < 0) return '.';
  final parent = trimmed.substring(0, slash).replaceFirst(RegExp(r'/+$'), '');
  return parent.isEmpty ? '/' : parent;
}

int _checkApk(String apk, StringSink report) {
  if (!FileSystemEntity.isFileSync(apk)) {
    report.writeln('Error: no such APK: $apk');
    return 2;
  }
  final ProcessResult zip;
  try {
    const text = Utf8Codec(allowMalformed: true);
    zip = Process.runSync(
      'unzip',
      ['-Z1', apk],
      stdoutEncoding: text,
      stderrEncoding: text,
    );
  } on ProcessException {
    report.writeln('Error: unzip is not installed');
    return 127;
  }
  if (zip.exitCode != 0) {
    report.write(zip.stderr);
    return zip.exitCode;
  }
  final entries = (zip.stdout as String).split('\n').toSet();
  final found = _apkMarkers.where(entries.contains).toList();
  if (found.isEmpty) return 0;
  report.writeln("Error: $apk bundles Google's non-free sign-in libraries:");
  found.map(_indented).forEach(report.writeln);
  _hint(report);
  return 1;
}

void _hint(StringSink report) => report
  ..writeln('       Use google_account_token instead (FOSS, AccountManager):')
  ..writeln('         google_account_token:')
  ..writeln('           git:')
  ..writeln('             url: https://github.com/kuhyx/utils')
  ..writeln('             ref: google_account_token-v0.1.0')
  ..writeln('             path: google_account_token')
  ..writeln('       See utils/google_account_token/README.md.');
