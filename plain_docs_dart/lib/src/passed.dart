import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:plain_docs/src/extract.dart';

const Duration _kept = Duration(days: 30);

String _hash(String text) =>
    '${sha256.convert(utf8.encode(text))}'.substring(0, 32);

/// The units that passed before, so the parser never sees a line twice: it
/// takes seconds to load, and a commit has ten for all its hooks.
class Passed {
  /// What passed under [parts]: all that can change a verdict.
  Passed(Map<String, String> environment, List<String> parts) {
    final given = environment['XDG_CACHE_HOME'] ?? '';
    final cache = given.isEmpty ? '${environment['HOME']}/.cache' : given;
    _file = File('$cache/plain-docs/passed/${_hash(parts.join('\x00'))}');
    try {
      _keys.addAll(_file.readAsLinesSync());
    } on FileSystemException {
      // Nothing passed yet.
    }
  }

  late final File _file;
  final Set<String> _keys = {};

  static String _keyOf(Unit unit) => _hash('${unit.kind}\x00${unit.text}');

  /// Whether [unit] passed.
  bool has(Unit unit) => _keys.contains(_keyOf(unit));

  /// Keeps [units]; that it cannot write is no error.
  void add(Iterable<Unit> units) {
    final fresh = {for (final unit in units) _keyOf(unit)}..removeAll(_keys);
    if (fresh.isEmpty) return;
    _keys.addAll(fresh);
    try {
      _file.parent.createSync(recursive: true);
      // One short append: two runs at once do not tear each other's lines.
      _file.writeAsStringSync(
        fresh.map((key) => '$key\n').join(),
        mode: FileMode.append,
      );
      final oldest = DateTime.now().subtract(_kept);
      for (final old in _file.parent.listSync()) {
        if (old.statSync().modified.isBefore(oldest)) old.deleteSync();
      }
    } on FileSystemException {
      return;
    }
  }
}
