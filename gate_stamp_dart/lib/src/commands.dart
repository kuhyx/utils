import 'dart:io';

import 'package:gate_stamp/src/hooks.dart';
import 'package:gate_stamp/src/inputs.dart';
import 'package:gate_stamp/src/shell.dart';
import 'package:gate_stamp/src/steps.dart';
import 'package:gate_stamp/src/store.dart';

const int _keepStamps = 20;

/// A line of `git diff-tree --name-status`: a licence added or edited.
final RegExp _licence = RegExp(r'^[AM]\t(LICEN[CS]E|COPYING)(\.(md|txt))?$');

/// Runs one command of `scripts/gate_stamp.sh` and gives its exit code.
Future<int> runGateStamp(List<String> args) async {
  try {
    if (args.isEmpty || args.first.isEmpty) _usage();
    final top = mustGit(['rev-parse', '--show-toplevel']);
    Directory.current = top;
    final rest = args.sublist(1);
    return await switch (args.first) {
      'check' => _check(),
      'write' => _write(dirtyOk: rest.firstOrNull == '--dirty-ok'),
      'full' => _full(rest),
      'step' => _step(rest),
      'steps' => _steps(rest),
      _ => _usage(),
    };
  } on Stop catch (stop) {
    return stop.code;
  }
}

Never _usage() {
  stdout.writeln(
    'Usage: $scriptName check | write [--dirty-ok] | full [--list] | '
    'step <hook-id> | steps [-j N]',
  );
  throw const Stop(2);
}

/// Exit code 2, unlike the 1 of [_write]: nothing was run.
Never _refuse(String why) {
  stderr.writeln('$scriptName step: $why');
  throw const Stop(2);
}

String _headTree() => treeOf('HEAD') ?? (throw const Stop(1));

/// The pre-push hook: has the tree that is pushed passed the gate?
Future<int> _check() async {
  // pre-commit names the pushed commit; a run by hand has none.
  final given = Platform.environment['PRE_COMMIT_TO_REF'] ?? '';
  final ref = given.isEmpty ? 'HEAD' : given;
  final tree = treeOf(ref);
  if (tree == null) {
    stderr.writeln('$scriptName: cannot resolve $ref^{tree}');
    return 1;
  }
  final path = recordPath('gate-stamp');
  final stamps = recordLines(path);
  if (stamps.any((line) => line.startsWith('$tree '))) {
    stdout.writeln('gate-stamp: tree ${short(tree)} passed the local gate');
    return 0;
  }
  final trees = [for (final line in stamps) line.trimLeft().split(' ').first];
  for (final stamped in trees) {
    if (!_differsByLicence(stamped, tree)) continue;
    stdout.writeln(
      'gate-stamp: tree ${short(tree)} is the gated ${short(stamped)} plus a '
      'licence text',
    );
    return 0;
  }
  final runner = File('${Directory.current.path}/scripts/test_changed.sh');
  if (recordLines(
    runner.path,
  ).any((line) => line.contains('TEST_CHANGED_BASE'))) {
    return await _testChanged(ref, runner.path);
  }
  final stamped = trees.firstOrNull ?? '';
  stderr
    ..writeln(
      'gate-stamp: tree ${short(tree)} of $ref has NOT passed the local gate',
    )
    ..writeln(
      stamped.isEmpty
          ? '  no stamp in $path'
          : '  stamped tree is ${short(stamped)} — something was committed '
                'after the gate',
    )
    ..writeln('''
  Either: ~/.claude/scripts/finish_auto.sh   (gate + commit + push)
  or:     scripts/check_gate_stamp.sh full --list   (manual-stage hook ids), then
          scripts/check_gate_stamp.sh step <id>     once per id, one call each;
          the last passing step stamps the tree, then push again
  or:     scripts/check_gate_stamp.sh steps [-j N]  (all missing ids side by side;
          as long as the slowest step, so run it in the background)''');
  return 1;
}

/// No suite reads a licence text at the top level, so the gate of [stamped]
/// covers [tree] when nothing else differs. A deleted one does not count.
bool _differsByLicence(String stamped, String tree) {
  final changes = git([
    'diff-tree', '-r', '--no-renames', '--name-status', stamped, tree, //
  ]);
  return changes != null &&
      changes.isNotEmpty &&
      changes.split('\n').every(_licence.hasMatch);
}

/// Tests what the pushed commits change, for as long as a push may take.
Future<int> _testChanged(String ref, String runner) {
  final from = Platform.environment['PRE_COMMIT_FROM_REF'] ?? '';
  // A new branch has no remote commit: compare with the default branch.
  final start = RegExp(r'^0*$').hasMatch(from) ? 'origin/HEAD' : from;
  final base =
      git(['merge-base', start, ref]) ??
      git(['rev-parse', '--verify', '--quiet', '$ref^']) ??
      ref;
  stdout.writeln(
    'gate-stamp: no stamp, so the changes since ${short(base)} are tested',
  );
  final utils = Platform.environment['UTILS_HOME'] ?? '';
  return runHere(
    '$utils/gate_cap/fit.sh',
    ['-t', '7', '--', runner],
    environment: {'TEST_CHANGED_BASE': base},
  );
}

/// Stamps the tree of HEAD, newest first. The stamps of other worktrees stay.
Future<int> _write({bool dirtyOk = false}) async {
  final dirty = dirtyFiles();
  if (dirty.isNotEmpty && !dirtyOk) {
    stderr
      ..writeln('$scriptName: working tree differs from HEAD — the gate ran on')
      ..writeln(
        '  content that is not what HEAD holds. Commit first, then stamp.',
      );
    return 1;
  }
  final tree = _headTree();
  final path = recordPath('gate-stamp');
  final lock = await RecordLock.of(path);
  replaceRecord(path, [
    '$tree ${_now()} $scriptName',
    ...recordLines(
      path,
    ).where((line) => !line.startsWith('$tree ')).take(_keepStamps - 1),
  ]);
  lock.release();
  final commit = mustGit(['rev-parse', '--short', 'HEAD']);
  stdout.writeln('gate-stamp: recorded tree ${short(tree)} for $commit');
  if (dirty.isNotEmpty) {
    stdout.writeln(
      '  (worktree also holds ${dirty.split('\n').length} uncommitted tracked '
      'change(s) the gate saw)',
    );
  }
  return 0;
}

/// `date -Is`.
String _now() {
  final now = DateTime.now();
  final offset = now.timeZoneOffset;
  String two(int n) => '${n.abs()}'.padLeft(2, '0');
  return '${now.toIso8601String().substring(0, 19)}'
      '${offset.isNegative ? '-' : '+'}'
      '${two(offset.inHours)}:${two(offset.inMinutes.remainder(60))}';
}

Future<int> _full(List<String> args) async {
  if (args.firstOrNull == '--list') {
    manualIds().forEach(stdout.writeln);
    return 0;
  }
  if (args.isNotEmpty) _usage();
  stdout
    ..writeln(
      "gate-stamp: hint: split this into <60 s calls with 'full --list' + "
      "'step <hook-id>'",
    )
    ..writeln(
      'gate-stamp: running the manual-stage hooks on all files (the old '
      'pre-push set)',
    );
  final code = await runHere('pre-commit', [
    'run', '--hook-stage', 'manual', '--all-files', //
  ]);
  return code == 0 ? await _write() : code;
}

Future<int> _step(List<String> args) async {
  if (args.length != 1 || args.single.isEmpty) _usage();
  final hook = args.single;
  final ids = manualIds();
  if (!ids.contains(hook)) {
    _refuse(
      "'$hook' is not a manual-stage hook (see: $scriptName full --list)",
    );
  }
  _refuseDirty();
  final tree = _headTree();
  final key = inputKey(hook);
  if (key != null && isGreen(hook, key)) {
    stdout.writeln(
      "gate-stamp: '$hook' skipped: its inputs (key ${short(key)}) already "
      'passed',
    );
  } else {
    final code = await runHere('pre-commit', [
      'run', '--hook-stage', 'manual', hook, '--all-files', //
    ]);
    if (code != 0) return code;
    if (key != null) await recordGreen(hook, key);
  }
  if (dirtyFiles().isNotEmpty || _headTree() != tree) {
    _refuse("'$hook' passed but the tree changed while it ran; not recorded.");
  }
  // `steps` runs several of these at once: without the lock a record is lost,
  // or two of them see "missing" and none writes the stamp. Held to the end.
  await RecordLock.of(recordPath('gate-steps'));
  recordStep(tree, hook);
  final missing = missingSteps(tree, ids);
  if (missing.isEmpty) {
    stdout.writeln(
      'gate-stamp: every manual-stage hook passed on tree ${short(tree)}; '
      'stamping',
    );
    return await _write();
  }
  stdout.writeln(
    "gate-stamp: '$hook' recorded for tree ${short(tree)}; still missing:",
  );
  for (final id in missing) {
    stdout.writeln('  $id');
  }
  return 0;
}

void _refuseDirty() {
  if (dirtyFiles().isEmpty) return;
  _refuse('working tree differs from HEAD — commit first, then run steps.');
}

Future<int> _steps(List<String> args) async {
  var jobs = 0;
  for (var at = 0; at < args.length; at += 2) {
    final isJobs = args[at] == '-j' || args[at] == '--jobs';
    final count = at + 1 < args.length ? args[at + 1] : '';
    if (!isJobs || !RegExp(r'^[1-9][0-9]*$').hasMatch(count)) _usage();
    jobs = int.parse(count);
  }
  _refuseDirty();
  final tree = _headTree();
  final ids = manualIds();
  final missing = missingSteps(tree, ids);
  if (missing.isEmpty) {
    stdout.writeln(
      'gate-stamp: every manual-stage hook already passed on tree '
      '${short(tree)}',
    );
    return await _write();
  }
  final passed = await StepRunner(tree).run(missing, ids.first, jobs);
  return passed ? await _check() : 1;
}
