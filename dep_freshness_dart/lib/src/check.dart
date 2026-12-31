import 'dart:io';

import 'package:dep_freshness/src/allowlist.dart';
import 'package:dep_freshness/src/cache.dart';
import 'package:dep_freshness/src/changed.dart';
import 'package:dep_freshness/src/discover.dart';
import 'package:dep_freshness/src/evaluate.dart';
import 'package:dep_freshness/src/excuse.dart';
import 'package:dep_freshness/src/models.dart';
import 'package:dep_freshness/src/net.dart';
import 'package:dep_freshness/src/report.dart';
import 'package:dep_freshness/src/resolve.dart';
import 'package:python_compat/python_compat.dart';

const Map<String, String> _flags = {
  '--all': 'check every manifest in the repo',
  '--strict': 'an undeterminable answer is a failure',
  '--refresh': 'ignore the cache and re-fetch every version',
  '--offline': 'never touch the network; cache only',
  '--exceptions-only': 'report the allowlist and nothing else',
  '--json': 'machine-readable output',
  '--changed': 'only the given paths that this branch changed',
};
const String _usage =
    'usage: check_dependency_freshness [-h] [--all] [--strict] [--refresh] '
    '[--offline]\n    [--exceptions-only] [--json] [--changed] [paths ...]';

/// All network time of a commit hook. The router dropped DNS queries when
/// more than that was asked at once.
const Duration _budget = Duration(seconds: 4);

/// The command: 0 all newest, 1 a dependency is behind or not pinned, 2 the
/// allowlist or the usage is wrong, 3 not to be found out.
Future<int> runDepFreshness(
  List<String> args, {
  StringSink? out,
  StringSink? err,
}) async {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  int wrong(String why) {
    warn.writeln('$_usage\ncheck_dependency_freshness: error: $why');
    return 2;
  }

  final on = <String>{};
  var paths = <String>[];
  var plain = false;
  for (final arg in args) {
    if (plain || !arg.startsWith('-') || arg == '-') {
      paths.add(arg);
    } else if (arg == '--') {
      plain = true;
    } else if (arg == '-h' || arg == '--help') {
      final rows = _flags.entries.map(
        (e) => '  ${e.key.padRight(20)}${e.value}',
      );
      say.writeln(
        '$_usage\n\nFail if any dependency is behind latest stable.\n\n'
        '${rows.join('\n')}',
      );
      return 0;
    } else {
      final known = _flags.keys.where(
        (flag) => flag == arg || (arg.length > 2 && flag.startsWith(arg)),
      );
      if (known.isEmpty) return wrong('unrecognized arguments: $arg');
      if (known.length > 1) return wrong('ambiguous option: $arg');
      on.add(known.single);
    }
  }
  if (on.contains('--changed') && paths.isNotEmpty) {
    paths = await onlyChanged(paths);
    if (paths.isEmpty) return 0;
  }
  final all = on.contains('--all');
  if (!all && paths.isEmpty && !on.contains('--exceptions-only')) {
    return wrong('give manifest paths, --all, or --exceptions-only');
  }
  final net = Net(
    offline: on.contains('--offline'),
    budget: on.contains('--strict') ? null : _budget,
  );
  try {
    return await _run(on, paths, net, say, warn);
  } on AllowlistError catch (error) {
    warn.writeln('Allowlist ERROR: $error');
    return 2;
  } finally {
    // An open connection keeps the program alive.
    net.close();
  }
}

Future<int> _run(
  Set<String> on,
  List<String> paths,
  Net net,
  StringSink say,
  StringSink warn,
) async {
  final (all, strict) = (on.contains('--all'), on.contains('--strict'));
  final json = on.contains('--json');
  final top = (await git(['rev-parse', '--show-toplevel']))?.trim() ?? '';
  final root = PythonPath(top.isEmpty ? Directory.current.path : top);
  final holds = loadHolds(root);
  if (on.contains('--exceptions-only')) {
    if (json) {
      say.writeln(jsonReport(const [], holds, 0));
    } else {
      holds.map(holdLine).forEach(warn.writeln);
    }
    return 0;
  }
  final resolver = Resolver(net, Cache(empty: on.contains('--refresh')));
  final targets = all
      ? await findManifests(root)
      : paths
            .map(PythonPath.new)
            .where((p) => FileSystemEntity.isFileSync(p.text) && isManifest(p));
  final findings = await _judgeAll(targets, resolver);
  final shared = sharedAllowlist();
  final verdict = await applyHolds(
    findings,
    holds,
    net: net,
    root: root,
    shared: root == shared.parent ? null : shared,
    wholeRepo: all,
    degraded: resolver.degraded,
  );
  writeHolds(warn, holds, verdict.cleared);
  if (verdict.dead.isNotEmpty) {
    for (final hold in verdict.dead) {
      warn.writeln(
        'Allowlist ERROR: ${hold.label} is no longer '
        'stale — remove the entry from ${hold.source}',
      );
    }
    return 2;
  }
  final failing = verdict.failing;
  bool open(Finding finding) => finding.severity == Severity.unknown;
  final unknown = failing.where(open).toList();
  final real = failing.where((finding) => !open(finding)).toList();
  if (json) {
    final code = real.isNotEmpty ? 1 : (unknown.isNotEmpty && strict ? 3 : 0);
    say.writeln(jsonReport(failing, holds, code));
    return code;
  }
  // Both are shown: an open one behind a stale one would fail the next run.
  final unsure = resolver.degraded.isNotEmpty
      ? resolver.degraded
      : [for (final finding in unknown) finding.dep.label];
  if (unsure.isNotEmpty) writeDegraded(warn, unsure);
  if (real.isNotEmpty) {
    writeFindings(warn, real, root);
    return 1;
  }
  return unsure.isNotEmpty && strict ? 3 : 0;
}

Future<List<Finding>> _judgeAll(
  Iterable<PythonPath> targets,
  Resolver resolver,
) async {
  final deps = targets.expand(parseManifest).toList();
  await resolver.prefetch(deps);
  final findings = <Finding>[];
  for (final dep in deps) {
    var finding = judge(dep, await resolver.latest(dep));
    final latest = finding?.latest;
    if (dep.ecosystem == 'npm' && latest != null) {
      final version = await resolver.installable(dep.name, latest);
      if (version != null && version != latest) {
        finding = judge(dep, Answer(version));
      }
    }
    if (finding != null) findings.add(finding);
  }
  return findings;
}
