import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/bootstrap.dart';
import 'package:repo_contract/src/cli.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/precommit.dart';
import 'package:repo_contract/src/sweep.dart';

const String _hookId = 'repo-contract';

const Command _command = Command(
  'hook_sync',
  "Brings the `files:` line of every repo's repo-contract hook up to date.",
  flags: {'--apply': 'rewrite the old ones'},
  rest: 'repos',
  most: -1,
);

/// The installer only looks for the id of the hook, so a wider `files:`
/// pattern does not reach a repo that has the hook. This writes that one line.
///
/// Gives 1 when a repo is behind, 0 when none is (or with `--apply`).
int runHookSync(
  List<String> args, {
  List<PythonPath>? roots,
  StringSink? out,
  StringSink? err,
}) {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  final (given, code) = _command.read(args, say, warn);
  if (given == null) return code;
  final line = pythonSplitLines(
    needText(template('pre-commit-snippet.yaml')),
  ).firstWhere((line) => line.startsWith('        files:'));
  final repos = given.rest.isEmpty
      ? findRepos(roots ?? sweepRoots())
      : given.rest.map(PythonPath.new);
  final counts = <String, int>{};
  for (final repo in repos) {
    final String state;
    try {
      if (needsHook(repo, _hookId)) {
        state = 'no hook';
      } else if (hookLine(repo, _hookId, 'files') == line) {
        state = 'current';
      } else if (given.on.contains('--apply')) {
        setHookLine(repo, _hookId, 'files', line);
        state = 'updated';
      } else {
        state = 'would update';
      }
    } on Unreadable catch (error) {
      warn.writeln('hook-sync: unreadable: $error');
      return 1;
    } on HookError catch (error) {
      warn.writeln('hook-sync: $error');
      return 1;
    }
    counts[state] = (counts[state] ?? 0) + 1;
    say.writeln('$state: $repo');
  }
  int count(String state) => counts[state] ?? 0;
  say.writeln(
    'hook-sync: ${count('would update')} stale, ${count('updated')} updated, '
    '${count('current')} current, ${count('no hook')} without the hook',
  );
  return count('would update') == 0 ? 0 : 1;
}
