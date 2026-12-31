import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/check.dart';
import 'package:repo_contract/src/cli.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/visibility.dart';

/// What the check says about one repo.
class SweepResult {
  /// The [problems] of the repo [name], or the [error] that stopped the check.
  const SweepResult(this.name, this.stacks, this.problems, {this.error});

  /// The name of its folder.
  final String name;

  /// Its stacks.
  final List<String> stacks;

  /// What breaks the contract.
  final List<String> problems;

  /// Why it could not be checked.
  final String? error;

  /// Whether nothing is wrong.
  bool get passed => problems.isEmpty && error == null;
}

/// The folders kuhy keeps his repos in.
List<PythonPath> sweepRoots() {
  final home = PythonPath(Platform.environment['HOME'] ?? '/');
  return [home / 'src', home];
}

/// The git repos right under [roots]; a worktree is none.
List<PythonPath> findRepos(List<PythonPath> roots) => [
  for (final root in roots)
    for (final folder in globSorted(root, RegExp('^[^.]')))
      if (isFolder(folder / '.git')) folder,
]..sort((a, b) => compareByCodePoint(a.text, b.text));

/// The check of [repo]; it is public when its origin is one of [public].
SweepResult sweepOne(PythonPath repo, Set<String> public) {
  try {
    final open = public.contains(originName(repo));
    final (problems, stacks) = violations(repo, public: open);
    return SweepResult(repo.name, stacks, problems);
  } on Unreadable catch (error) {
    return SweepResult(repo.name, [], [], error: 'unreadable: $error');
  }
}

String _row(SweepResult result) {
  final verdict = result.passed ? 'PASS' : 'FAIL';
  final stacks = result.stacks.isEmpty ? '-' : result.stacks.join(', ');
  final detail = result.error ?? result.problems.join('; ');
  return '| ${result.name} | $verdict | $stacks '
      '| ${detail.replaceAll('|', '/')} |';
}

/// The report as Markdown.
String renderSweep(List<SweepResult> results) {
  final (all, failed) = (<String, int>{}, <String, int>{});
  for (final result in results) {
    final stack = result.stacks.firstOrNull ?? 'none';
    all[stack] = (all[stack] ?? 0) + 1;
    failed[stack] = (failed[stack] ?? 0) + (result.passed ? 0 : 1);
  }
  final passed = results.where((result) => result.passed).length;
  return [
    '# Repo contract sweep',
    '',
    '${results.length} repos: $passed pass, ${results.length - passed} fail.',
    '',
    '| primary stack | repos | fail |',
    '|---|---|---|',
    for (final stack in all.keys.toList()..sort(compareByCodePoint))
      '| $stack | ${all[stack]} | ${failed[stack]} |',
    '',
    '| repo | result | stacks | missing |',
    '|---|---|---|---|',
    for (final result in results) _row(result),
    '',
  ].join('\n');
}

const Command _command = Command(
  'sweep',
  'Checks every git repo right under ~/src and ~, and writes a report.',
  flags: {'--dry-run': 'print the report, write nothing'},
  options: {
    '--out':
        'the report; ~/data/claude-scratch/repo-contract/SWEEP.md by default',
  },
);

/// The sweep of [roots]: always 0. [public] are the names of public repos.
int runSweep(
  List<String> args, {
  List<PythonPath>? roots,
  Set<String>? public,
  StringSink? out,
  StringSink? err,
}) {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  final (given, code) = _command.read(args, say, warn);
  if (given == null) return code;
  final repos = findRepos(roots ?? sweepRoots());
  final open = public ?? publicNames();
  if (open.isEmpty) {
    warn.writeln(
      'sweep: no list of public repos from gh, so no browser-version check',
    );
  }
  final results = [for (final repo in repos) sweepOne(repo, open)];
  final passed = results.where((result) => result.passed).length;
  final summary =
      'repo-contract sweep: ${results.length} repos, $passed pass, '
      '${results.length - passed} fail';
  final report = renderSweep(results);
  if (given.on.contains('--dry-run')) {
    say.write(report);
    warn.writeln('$summary (dry run, nothing written)');
    return 0;
  }
  final path =
      given.values['--out'] ??
      '${Platform.environment['HOME']}'
          '/data/claude-scratch/repo-contract/SWEEP.md';
  writeText(PythonPath(path), report);
  say.writeln('$summary -> $path');
  return 0;
}
