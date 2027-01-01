import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';

final RegExp _key = RegExp(
  '^([$pythonSpaceClass]*)-?[$pythonSpaceClass]*'
  '["\']?([A-Za-z0-9_.@/-]+)["\']?[$pythonSpaceClass]*[:=]',
);

/// The lines of [path], bad bytes replaced; none when it cannot be read.
List<String> looseLines(PythonPath path) {
  try {
    final bytes = File(path.text).readAsBytesSync();
    return pythonSplitLines(
      utf8
          .decode(bytes, allowMalformed: true)
          .replaceAll(RegExp(r'\r\n?'), '\n'),
    );
  } on FileSystemException {
    return const [];
  }
}

/// The line that most likely declares each key of [path].
///
/// A key inside one of [sections] beats one outside, then the least indented
/// one wins: an app also has a config block with the name of a package.
Map<String, int> lineIndex(PythonPath path, [Set<String> sections = const {}]) {
  final best = <String, (int, int, int)>{};
  var inside = sections.isEmpty;
  for (final (i, line) in looseLines(path).indexed) {
    final match = _key.firstMatch(line);
    if (match == null) continue;
    final key = match[2]!;
    final depth = _width(match[1]!);
    if (depth == 0 && sections.isNotEmpty) inside = sections.contains(key);
    final outside = inside ? 0 : 1;
    final known = best[key];
    if (known == null ||
        outside < known.$1 ||
        (outside == known.$1 && depth < known.$2)) {
      best[key] = (outside, depth, i + 1);
    }
  }
  return {for (final e in best.entries) e.key: e.value.$3};
}

/// The line of each key inside one JSON object, [section], of [path].
///
/// The block runs from the `"section": {` line to the next line that is
/// indented no deeper. Empty when the file is not laid out that way.
Map<String, int> sectionIndex(PythonPath path, String section) {
  final start = lineIndex(path)[section] ?? 0;
  if (start == 0) return const {};
  final lines = looseLines(path);
  final outer = _width(_indent.stringMatch(lines[start - 1])!);
  final found = <String, int>{};
  for (var i = start; i < lines.length; i++) {
    final line = lines[i];
    if (pythonStrip(line).isEmpty) continue;
    if (_width(_indent.stringMatch(line)!) <= outer) break;
    final match = _key.firstMatch(line);
    if (match != null) found.putIfAbsent(match[2]!, () => i + 1);
  }
  return found;
}

final RegExp _indent = RegExp('^[$pythonSpaceClass]*');

/// The width of an indent with a tab stop at every fourth column.
int _width(String indent) => indent.codeUnits.fold(
  0,
  (at, unit) => unit == 0x09 ? (at ~/ 4 + 1) * 4 : at + 1,
);
