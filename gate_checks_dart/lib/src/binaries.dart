import 'dart:convert';
import 'dart:io';

import 'package:gate_checks/src/glob.dart';
import 'package:gate_checks/src/lines.dart';

const String _allowlist = '.binary-allowlist';

const List<String> _blocked = [
  // Images
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'svg', 'ico', 'bmp', 'tiff', 'tif',
  'psd',
  // Audio and video
  'mp3', 'mp4', 'wav', 'avi', 'mkv', 'flac', 'ogg', 'wma', 'aac', 'm4a', 'mov',
  'wmv', 'flv',
  // Archives
  'zip', 'tar', 'gz', 'tgz', 'bz2', 'xz', '7z', 'rar',
  // Documents
  'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
  // Fonts
  'ttf', 'woff', 'woff2', 'eot', 'otf',
  // Compiled code
  'o', 'so', 'a', 'exe', 'dll', 'dylib', 'pyc', 'pyo', 'class',
  // Data. A live SQLite database is three files: blocking only the first one
  // blocks nothing useful.
  'apkg', 'bin', 'flat', 'db', 'sqlite', 'sqlite3', 'sqlite3-wal',
  'sqlite3-shm',
];

final RegExp _ending = RegExp('\\.(${_blocked.join('|')})\$');
final RegExp _comment = RegExp('^[$space]*#');
final RegExp _onlySpaces = RegExp(r'^ *$');

/// Names the binary files among [files] that git tracks and the allowlist of
/// the repo does not take; 1 when there is one.
int runNoBinaries(List<String> files, {StringSink? out}) {
  final report = out ?? stdout;
  final suspects = [
    for (final file in files)
      if (_ending.hasMatch(file.toLowerCase())) file,
  ];
  if (suspects.isEmpty) return 0;
  final allowed = [
    if (FileSystemEntity.isFileSync(_allowlist))
      for (final line in linesOf(_allowlist))
        if (!_comment.hasMatch(line) && !_onlySpaces.hasMatch(line)) line,
  ];
  // A path that is deleted or untracked is not the business of this check.
  final tracked = _trackedOf(suspects);
  final found = [
    for (final file in suspects)
      if (tracked.contains(file) &&
          !allowed.any((glob) => shellGlob(file, glob)))
        file,
  ];
  if (found.isEmpty) return 0;
  for (final file in found) {
    report.writeln('BLOCKED: $file');
  }
  report
    ..writeln()
    ..writeln('ERROR: binary/image files must not be committed.')
    ..writeln('Options:')
    ..writeln('  1. Keep them outside the repo (preferred).')
    ..writeln('  2. Add a glob to $_allowlist, for genuinely essential files.');
  return 1;
}

Set<String> _trackedOf(List<String> files) {
  final git = Process.runSync(
    'git',
    ['ls-files', '-z', '--', ...files],
    stdoutEncoding: const Utf8Codec(allowMalformed: true),
    stderrEncoding: const Utf8Codec(allowMalformed: true),
  );
  return (git.stdout as String).split('\u0000').toSet();
}
