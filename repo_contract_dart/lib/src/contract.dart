import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/shlex.dart';

/// The entries that `## Commands` must have, in this order.
const List<String> keys = [
  'run', 'test', 'test-changed', 'lint', 'coverage', 'coverage-gaps', //
];
const Set<String> _quietKeys = {'test', 'test-changed', 'lint', 'coverage'};

/// The heading of the section.
const String heading = '## Commands';

/// The command that every `coverage-gaps` entry starts with.
const String lister = 'coverage-gaps';

const String _s = '[$pythonSpaceClass]';
final RegExp _entry = RegExp('^[-*]$_s+([a-z-]+):$_s*(.*?)$_s*\$');
final RegExp _command = RegExp('^`([^`]+)`');
final RegExp _none = RegExp('^n/a$_s*(?::$_s*(.*)|\\($_s*(.*?)$_s*\\))$_s*\$');
final RegExp _placeholder = RegExp(
  '<[A-Za-z][A-Za-z _-]*>'
  '|(?<![$pythonWordClass])(?:FILL IN|TODO)(?![$pythonWordClass])'
  r'|\.\.\.',
  unicode: true,
);
final RegExp _verbose = RegExp(r'^(-v+|--verbose|--reporter=expanded)\n?$');
final RegExp _runner = RegExp(
  'pytest|flutter|jest|vitest|go test|cargo|gradlew|bats|npm|pnpm|yarn',
);

/// One `- key: value` line: a [command], or none with its [reason].
class Entry {
  /// A line of the section.
  const Entry(this.key, {this.command, this.reason});

  /// One of [keys].
  final String key;

  /// The command between the backticks.
  final String? command;

  /// Why there is no command.
  final String? reason;
}

bool _isFence(String line) => pythonStrip(line).startsWith('```');

/// The lines of the section; none if it is absent. Code fences are skipped.
List<String> commandsSection(String text) {
  final lines = <String>[];
  var (inside, fenced) = (false, false);
  for (final line in pythonSplitLines(text)) {
    if (_isFence(line)) {
      fenced = !fenced;
    } else if (!fenced && line.startsWith('## ')) {
      inside = pythonStrip(line) == heading;
      continue;
    }
    if (inside) lines.add(line);
  }
  return lines;
}

/// Whether the heading stands outside a code fence.
bool hasSection(String text) {
  var fenced = false;
  for (final line in pythonSplitLines(text)) {
    if (_isFence(line)) {
      fenced = !fenced;
    } else if (!fenced && pythonStrip(line) == heading) {
      return true;
    }
  }
  return false;
}

/// The entries by key, and what is wrong with how they are written.
(Map<String, Entry>, List<String>) parseEntries(String text) {
  final entries = <String, Entry>{};
  final problems = <String>[];
  for (final line in commandsSection(text)) {
    final match = _entry.firstMatch(line);
    final key = match?[1];
    if (match == null || !keys.contains(key)) continue;
    if (entries.containsKey(key)) {
      problems.add("duplicate '- $key:' entry");
      continue;
    }
    final value = match[2]!;
    final command = _command.firstMatch(value)?[1];
    final none = _none.firstMatch(value);
    final first = none?[1] ?? '';
    final reason = pythonStrip(first.isEmpty ? none?.group(2) ?? '' : first);
    if (command != null) {
      entries[key!] = Entry(key, command: pythonStrip(command));
    } else if (reason.isNotEmpty) {
      entries[key!] = Entry(key, reason: reason);
    } else if (value.startsWith('n/a')) {
      problems.add("'- $key:' n/a must carry a reason: 'n/a: <why>'");
    } else {
      problems.add("'- $key:' needs a backticked command or 'n/a: <why>'");
    }
  }
  return (entries, problems);
}

List<String> _tokens(String command) =>
    shellSplit(command) ??
    command.split(RegExp('$_s+')).where((token) => token.isNotEmpty).toList();

/// Whether the command asks for a long output.
bool isVerbose(String command) =>
    _tokens(command).any(_verbose.hasMatch) ||
    command.contains('--reporter expanded');

/// Whether a shell script starts a test tool with a long output.
bool verboseInScript(String text) => pythonSplitLines(text).any(
  (line) =>
      !pythonStrip(line).startsWith('#') &&
      _runner.hasMatch(line) &&
      isVerbose(line),
);

/// What is wrong with one command.
List<String> entryProblems(Entry entry) {
  final command = entry.command;
  if (command == null) return const [];
  final key = entry.key;
  return [
    if (_placeholder.hasMatch(command))
      "'- $key:' still holds a placeholder: $command",
    if (_quietKeys.contains(key) && isVerbose(command))
      "'- $key:' must be quiet by default (verbose flag in: $command)",
  ];
}

/// The first word of the command that names a file of the repo.
PythonPath? scriptToken(String command, PythonPath repo) {
  for (final token in _tokens(command)) {
    final named =
        token.contains('/') || token.endsWith('.sh') || token.endsWith('.py');
    if (!named) continue;
    final path = repo / token;
    if (FileSystemEntity.isFileSync(path.text)) return path;
  }
  return null;
}
