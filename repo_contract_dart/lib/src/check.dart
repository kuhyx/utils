import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/calendar_app.dart';
import 'package:repo_contract/src/cli.dart';
import 'package:repo_contract/src/component_styles.dart';
import 'package:repo_contract/src/contract.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/launcher.dart';
import 'package:repo_contract/src/no_actions.dart';
import 'package:repo_contract/src/one_word.dart';
import 'package:repo_contract/src/site_app.dart';
import 'package:repo_contract/src/stacks.dart';
import 'package:repo_contract/src/text_split.dart';
import 'package:repo_contract/src/visibility.dart';
import 'package:repo_contract/src/web.dart';

/// A file that the contract needs is there but cannot be read.
class Unreadable implements Exception {
  /// Says which one.
  const Unreadable(this.path);

  /// The file.
  final PythonPath path;

  @override
  String toString() => '$path: not a readable UTF-8 file';
}

/// The text of CLAUDE.md, links followed; null when it is absent.
String? readDoc(PythonPath repo) {
  final doc = repo / 'CLAUDE.md';
  if (!pathExists(doc)) return null;
  return pythonReadText(doc.text) ?? (throw Unreadable(doc));
}

String _missingDoc(PythonPath repo) {
  if (FileSystemEntity.isLinkSync((repo / 'CLAUDE.md').text)) {
    return 'CLAUDE.md is a dangling symlink';
  }
  return isFile(repo / 'AGENTS.md')
      ? 'CLAUDE.md missing: symlink it to AGENTS.md (ln -s AGENTS.md CLAUDE.md)'
      : 'CLAUDE.md missing (or AGENTS.md that CLAUDE.md symlinks to)';
}

/// test-changed must run a quiet script that exists.
List<String> _changedProblems(PythonPath repo, String command) {
  final script = scriptToken(command, repo);
  if (script == null) {
    const wrong =
        "'- test-changed:' must invoke an existing changed-files "
        'script (e.g. scripts/test_changed.sh)';
    return [wrong];
  }
  final text = pythonReadText(script.text) ?? (throw Unreadable(script));
  final name = script.relativeTo(repo);
  return [
    if (File(script.text).statSync().mode & 0x49 == 0)
      '$name is not executable',
    if (verboseInScript(text)) '$name runs a test tool verbosely',
  ];
}

/// Rules about more than one entry: n/a against real tests, and the lister of
/// the coverage gaps.
List<String> _togetherProblems(
  PythonPath repo,
  Map<String, Entry> entries,
  List<String> stacks,
) {
  bool runs(String key) => entries[key]!.command != null;
  if (!runs('test')) {
    return [
      if (hasTests(repo, stacks))
        "'- test:' is n/a but the repo contains tests",
      for (final key in ['test-changed', 'coverage', 'coverage-gaps'])
        if (runs(key)) "'- $key:' must be n/a when test is n/a",
    ];
  }
  final gaps = entries['coverage-gaps']!.command;
  const noLister =
      "'- coverage-gaps:' must run the shared lister: "
      '`coverage-gaps <report>`';
  return [
    if (!runs('test-changed'))
      "'- test-changed:' cannot be n/a while test is a real command",
    if (runs('coverage') && gaps == null) noLister,
    if (gaps != null && pythonSplit(gaps).firstOrNull != lister)
      "'- coverage-gaps:' must start with `$lister <report>`",
  ];
}

/// What is wrong with the `## Commands` section.
List<String> _docProblems(PythonPath repo, List<String> stacks) {
  final text = readDoc(repo);
  if (text == null) return [_missingDoc(repo)];
  if (!hasSection(text)) return ["CLAUDE.md has no '$heading' section"];
  final (entries, problems) = parseEntries(text);
  final absent = keys.where((key) => !entries.containsKey(key));
  if (absent.isNotEmpty) {
    final names = absent.map((key) => '- $key:').join(', ');
    return [...problems, "'$heading' is missing: $names"];
  }
  final changed = entries['test-changed']!.command;
  return [
    ...problems,
    for (final entry in entries.values) ...entryProblems(entry),
    if (changed != null) ..._changedProblems(repo, changed),
    ..._togetherProblems(repo, entries, stacks),
  ];
}

/// All that breaks the contract in [repo], and the stacks found there.
///
/// No repo may have a GitHub workflow. Websites also owe the AgentReady gate,
/// Flutter apps the launcher rules, repos on the shared components no look of
/// their own, apps no calendar but kuhy's own and at most one word per thing
/// on a screen, and [public] repos a browser version; these are reported
/// whatever state the Commands section is in. Throws [Unreadable].
(List<String>, List<String>) violations(
  PythonPath repo, {
  bool public = false,
}) {
  final stacks = detectStacks(repo);
  return (
    [
      ..._docProblems(repo, stacks),
      ...actionProblems(repo),
      ...agentReadyProblems(repo),
      ...launcherProblems(repo),
      ...styleProblems(repo),
      ...calendarProblems(repo),
      ...oneWordProblems(repo),
      ...siteAppProblems(repo, public: public),
    ],
    stacks,
  );
}

const Command _command = Command(
  'check_repo_contract',
  'Fails when the repo breaks the contract in utils/repo_contract/README.md.',
  options: {'--repo': 'the repo; the current folder by default'},
);

/// The gate: 0 pass, 1 broken rules (printed), 2 no repo or an unreadable
/// CLAUDE.md.
int runRepoContract(List<String> args, {StringSink? out, StringSink? err}) {
  final warn = err ?? stderr;
  final (given, code) = _command.read(args, out ?? stdout, warn);
  if (given == null) return code;
  final repo = fullPath(given.values['--repo']);
  if (!isFolder(repo) || !pathExists(repo / '.git')) {
    warn.writeln('repo-contract: $repo is not a git repo');
    return 2;
  }
  final List<String> found;
  try {
    (found, _) = violations(repo, public: ciSaysPublic(repo));
  } on Unreadable catch (error) {
    warn.writeln('repo-contract: unreadable: $error');
    return 2;
  }
  for (final problem in found) {
    warn.writeln('repo-contract: ${repo.name}: $problem');
  }
  return found.isEmpty ? 0 : 1;
}
