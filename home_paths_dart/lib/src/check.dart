import 'dart:io';

import 'package:home_paths/src/patterns.dart';
import 'package:python_compat/python_compat.dart';

/// The eleven names `~` may hold, in step with `[root] allow` in the
/// home-tidy.toml of system-maintenance; home-tidy never moves a dotfile.
const Set<String> _allowed = {
  'src', 'vendor', 'services', 'data', 'media', 'games', 'sdk', 'archive', //
  'inbox', 'Downloads', 'Documents',
};

/// File system roots, and the home layouts of macOS and Windows that
/// cross-platform code builds with good reason.
const Set<String> _ignoredSegments = {
  'root', 'usr', 'etc', 'opt', 'tmp', 'var', 'home', //
  'Library', 'AppData', 'Applications', 'Developer',
};

/// Trees of others. `synced` is ~/.claude/skills/synced: copies that are made
/// again, so an edit there would not stick.
const Set<String> _thirdParty = {
  'mcp-servers', 'vendor', 'node_modules', 'third_party', 'vendored', //
  'synced',
};

/// Tests spell the old paths on purpose.
const Set<String> _tests = {'tests', 'test', 'testdata', 'fixtures'};

/// A path in a comment is stale text at worst; it was 60% of the first run.
const List<String> _comments = ['#', '//', '*', '--', '///', '/*'];

const Set<String> _code = {
  '.py', '.dart', '.sh', '.bash', '.zsh', '.ts', '.tsx', '.js', '.jsx', //
  '.go', '.rs', '.toml', '.yaml', '.yml',
};

const Set<String> _pruned = {
  '.git', 'node_modules', '__pycache__', '.venv', 'venv', '.ci-mirror-venv', //
  'build', '.dart_tool', 'dist', '.mypy_cache', '.pytest_cache', 'target',
};

/// A line with this marker names the old layout on purpose.
const String allowMarker = 'home-paths: allow';

final RegExp _indent = RegExp('^[$pythonSpaceClass]+');

/// One home path whose first segment cannot be right.
class Finding {
  /// Creates a finding.
  const Finding(this.path, this.line, this.segment, this.pattern, this.text);

  /// The file.
  final PythonPath path;

  /// The line number, from 1.
  final int line;

  /// The first segment after `~`.
  final String segment;

  /// The name of the pattern that found it.
  final String pattern;

  /// The whole line.
  final String text;

  /// One line that names the file, the segment and the fix.
  String render([PythonPath? root]) {
    final where = (root == null ? null : path.relativeTo(root)) ?? path;
    final names = (_allowed.toList()..sort()).join(', ');
    return '${where.text}:$line: builds ~/$segment — ~ holds only $names. '
        'Did you mean ~/src/$segment?  [$pattern]\n    ${pythonStrip(text)}';
  }
}

/// Every finding in [text].
List<Finding> scanText(String path, String text) {
  final out = <Finding>[];
  for (final (i, line) in pythonSplitLines(text).indexed) {
    final code = line.replaceFirst(_indent, '');
    if (line.contains(allowMarker) || _comments.any(code.startsWith)) continue;
    // `${HOME}/x` fits two patterns, and one path is one finding.
    final seen = <String>{};
    for (final (pattern, segment) in firstSegments(line)) {
      if (_allowed.contains(segment) || _ignoredSegments.contains(segment)) {
        continue;
      }
      // One character is a placeholder in a doc text, as in `~/x`.
      if (!seen.add(segment) || segment.length == 1) continue;
      out.add(Finding(PythonPath(path), i + 1, segment, pattern, line));
    }
  }
  return out;
}

bool _isTest(PythonPath path) =>
    path.name.startsWith('test_') || path.stem.endsWith('_test');

/// The findings in one file; none if it is no code, a test or unreadable.
List<Finding> scanFile(String file) {
  final path = PythonPath(file);
  if (!_code.contains(path.suffix) || _isTest(path)) return const [];
  if (path.parts.any((p) => _thirdParty.contains(p) || _tests.contains(p))) {
    return const [];
  }
  if (!FileSystemEntity.isFileSync(path.text)) return const [];
  final text = pythonReadText(path.text);
  return text == null ? const [] : scanText(path.text, text);
}

/// Every file under [root] that gets checked, in Python's order.
List<PythonPath> walk(PythonPath root) {
  bool skipped(String part) =>
      _pruned.contains(part) ||
      _thirdParty.contains(part) ||
      _tests.contains(part);
  if (root.parts.any(skipped)) return const [];
  final out = <PythonPath>[];
  void visit(Directory dir) {
    final List<FileSystemEntity> found;
    try {
      found = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final entry in found) {
      final path = PythonPath(entry.path);
      if (skipped(path.name)) continue;
      if (entry is Directory) {
        visit(entry);
      } else if (_code.contains(path.suffix) &&
          !_isTest(path) &&
          FileSystemEntity.isFileSync(path.text)) {
        out.add(path);
      }
    }
  }

  visit(Directory(root.text));
  return out..sort((a, b) => a.compareTo(b));
}

const String _usage = '''
Fail when code builds a ``~/<name>`` path that ``~`` may not contain.

Exit codes: 0 clean, 1 findings, 2 bad usage.

Usage:
    check_home_paths.sh <file> [<file> ...]   # pre-commit passes changed files
    check_home_paths.sh --all [<root>]        # whole tree, default cwd
''';

String _resolved(String path) {
  final full = PythonPath(Directory.current.path) / path;
  try {
    return Directory(full.text).resolveSymbolicLinksSync();
  } on FileSystemException {
    return full.text;
  }
}

/// The command: 1 on findings, 2 on bad usage.
int runHomePaths(List<String> args, {StringSink? out, StringSink? err}) {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  if (args.isEmpty) {
    warn.writeln(_usage);
    return 2;
  }
  PythonPath? base;
  var files = args;
  if (args.first == '--all') {
    base = PythonPath(_resolved(args.length > 1 ? args[1] : '.'));
    files = [for (final path in walk(base)) path.text];
  }
  final findings = [for (final file in files) ...scanFile(file)];
  for (final finding in findings) {
    say.writeln(finding.render(base));
  }
  if (findings.isEmpty) return 0;
  warn.writeln(
    '\n${findings.length} home-relative path(s) point outside the ~ layout.',
  );
  return 1;
}
