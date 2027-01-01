import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/files.dart';

/// How much of a file is looked at in one go.
const int chunkSize = 8 * 1024 * 1024;
const int _overlap = 512;

/// How many hits a refusal names.
const int shownHits = 20;

/// A kind of string that must not go to strangers.
///
/// A compiled Dart program runs a RegExp slowly, so `pattern` looks only at a
/// chunk that has one of `signs`; what it matches always holds one. They are
/// looked for in small letters when `folded`.
typedef _Rule = ({
  String name,
  List<String> signs,
  bool folded,
  RegExp pattern,
});

_Rule _rule(
  String name,
  List<String> signs,
  String pattern, {
  bool folded = false,
}) => (
  name: name,
  signs: signs,
  folded: folded,
  pattern: RegExp(pattern, caseSensitive: !folded),
);

// The text is Latin-1, one letter per byte, and `\s` would also match 0xa0.
// ignore_for_file: missing_whitespace_between_adjacent_strings
final List<_Rule> _rules = [
  _rule('private subdomain', [
    '.kuhy.duckdns.org',
  ], r'[a-z0-9-]+\.kuhy\.duckdns\.org'),
  _rule('private cloud host', [
    'kuhy-cloud.duckdns.org',
  ], r'kuhy-cloud\.duckdns\.org'),
  _rule('LAN address', [
    '192.168.',
  ], r'(?<![\d.])192\.168\.\d{1,3}\.\d{1,3}(?![\d.])'),
  _rule('home path', ['/home/kuhy'], r'/home/kuhy\b'),
  _rule('GitHub token', [
    'ghp_', 'gho_', 'ghu_', 'ghs_', 'ghr_', 'github_pat_', //
  ], r'\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_\w{40,})'),
  _rule('Google API key', ['AIza'], r'\bAIza[0-9A-Za-z_-]{35}'),
  _rule('Firebase database', [
    '.firebaseio.com', '.firebasedatabase.app', //
  ], r'[a-z0-9-]+\.(?:firebaseio\.com|firebasedatabase\.app)'),
  _rule('Anthropic or OpenAI key', [
    'sk-',
  ], r'\bsk-(?:ant-|proj-)?[A-Za-z0-9_-]{32,}'),
  // Godot's stock wasm holds the bare PEM headers (its TLS library), so a
  // header counts only with a key after it.
  _rule(
    'private key',
    ['PRIVATE KEY-----'],
    '-----BEGIN [A-Z ]*PRIVATE KEY-----'
        r'''(?:[ \t\n\r\f\v"'+,]|\\[rn]|(?:Proc-Type|DEK-Info):[^\n\\]{1,80})*'''
        '[A-Za-z0-9+/]{40}',
  ),
  _rule('sync data repo', ['kuhyx/'], r'kuhyx/(?:syncs|claude-config|cv)\b'),
  _rule(
    'mail address',
    ['kuhy', 'rudnicki'],
    r'\b[A-Za-z0-9._%+-]*(?:kuhy|rudnicki)[A-Za-z0-9._%+-]*'
        r'@[a-z0-9.-]+\.[a-z]{2,}',
    folded: true,
  ),
];

/// One string in one file that must not go to strangers.
class Hit {
  /// Creates the hit.
  const Hit(this.rule, this.path, this.text);

  /// Which rule it breaks.
  final String rule;

  /// The file, from the root of the build.
  final String path;

  /// The string.
  final String text;

  @override
  String toString() => '$rule in $path: $text';
}

/// The file in pieces of [size] that overlap, so that a match across a border
/// is found.
Iterable<String> _chunks(PythonPath path, int size) sync* {
  final file = File(path.text).openSync();
  try {
    var tail = Uint8List(0);
    while (true) {
      final piece = file.readSync(size);
      if (piece.isEmpty) return;
      yield String.fromCharCodes(tail) + String.fromCharCodes(piece);
      final from = piece.length > _overlap ? piece.length - _overlap : 0;
      tail = Uint8List.sublistView(piece, from);
    }
  } finally {
    file.closeSync();
  }
}

/// The distinct hits in one file, without the strings in [allow].
List<Hit> scanFile(
  PythonPath path,
  String label,
  List<String> allow, {
  int chunk = chunkSize,
}) {
  final allowed = {
    for (final text in allow) String.fromCharCodes(utf8.encode(text)),
  };
  final seen = <(String, String), Hit>{};
  for (final text in _chunks(path, chunk)) {
    String? small;
    for (final rule in _rules) {
      final where = rule.folded ? small ??= text.toLowerCase() : text;
      if (!rule.signs.any(where.contains)) continue;
      for (final match in rule.pattern.allMatches(text)) {
        final found = match[0]!;
        if (allowed.contains(found)) continue;
        seen.putIfAbsent((
          rule.name,
          found,
        ), () => Hit(rule.name, label, found));
      }
    }
  }
  return [...seen.values];
}

/// Every hit below [root]. A source map and a link are hits themselves.
List<Hit> scanTree(
  PythonPath root,
  List<String> allow, {
  int chunk = chunkSize,
}) {
  final hits = <Hit>[];
  for (final path in below(root)) {
    final label = path.relativeTo(root)!.text;
    final link = Link(path.text);
    if (link.existsSync()) {
      hits.add(Hit('symlink', label, link.targetSync()));
    } else if (isFile(path)) {
      if (path.suffix == '.map') {
        hits.add(Hit('source map', label, 'drop it from the build'));
      }
      hits.addAll(scanFile(path, label, allow, chunk: chunk));
    }
  }
  return hits;
}
