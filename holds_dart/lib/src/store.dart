/// Reads and writes the hold file that the Python twin shares.
library;

import 'dart:convert';
import 'dart:io';

import 'package:holds/src/model.dart';

/// `$HOLDS_DATA` or `~/.local/share/holds/holds.json`.
File defaultFile(Map<String, String> env) {
  final override = env['HOLDS_DATA'] ?? '';
  if (override.isNotEmpty) return File(override);
  final home = env['HOME'] ?? '';
  if (home.isEmpty) {
    throw const HoldsException('hold file unreadable: HOME is not set');
  }
  return File('$home/.local/share/holds/holds.json');
}

/// All holds; a missing file is empty, anything unreadable throws.
List<Hold> load(File file) {
  try {
    final bytes = file.readAsBytesSync();
    // The decoder drops a byte order mark without a word; Python refuses it.
    if (bytes case [0xef, 0xbb, 0xbf, ...]) {
      throw const FormatException('it starts with a byte order mark');
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    final rows = decoded is Map<String, Object?> ? decoded['holds'] : null;
    if (rows is! List<Object?>) {
      throw const FormatException("'holds' is not a list");
    }
    return [for (final row in rows) Hold.fromRow(row)];
  } on PathNotFoundException {
    return [];
  } on FileSystemException catch (error) {
    throw HoldsException('hold file unreadable: ${file.path}: $error');
  } on FormatException catch (error) {
    throw HoldsException(
      'hold file unreadable: ${file.path}: ${error.message}',
    );
  }
}

/// Replaces the file in one move with [holds] sorted by start.
void save(File file, List<Hold> holds) {
  file.parent.createSync(recursive: true);
  final order = [for (final (at, hold) in holds.indexed) (at, hold)]
    ..sort((a, b) {
      final byStart = a.$2.wallStart.compareTo(b.$2.wallStart);
      return byStart != 0 ? byStart : a.$1.compareTo(b.$1);
    });
  final text = const JsonEncoder.withIndent('  ').convert({
    'holds': [for (final (_, hold) in order) hold.toRow()],
  });
  File('${file.path}.tmp')
    ..writeAsStringSync('${_ascii(text)}\n', flush: true)
    ..renameSync(file.path);
}

/// Escapes what Python's `json.dumps` escapes, so both write the same bytes.
String _ascii(String json) => json.replaceAllMapped(
  RegExp(r'[^\x00-\x7e]'),
  (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
);
