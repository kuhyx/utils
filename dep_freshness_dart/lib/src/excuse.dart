import 'dart:io';

import 'package:dep_freshness/src/discover.dart';
import 'package:dep_freshness/src/models.dart';
import 'package:dep_freshness/src/net.dart';
import 'package:python_compat/python_compat.dart';

/// What the allowlist makes of the findings.
class Verdict {
  /// The findings that no hold covers.
  final List<Finding> failing = [];

  /// The holds that excuse nothing any more: they must go.
  final List<Hold> dead = [];

  /// The holds whose upstream has moved on.
  final Set<String> cleared = {};
}

/// Splits [findings] by [holds].
///
/// A hold of the [shared] file may excuse nothing here: not every repo has
/// that package. Only a run over the [wholeRepo] can tell that a hold is dead,
/// as a commit hook sees some manifests only.
Future<Verdict> applyHolds(
  List<Finding> findings,
  List<Hold> holds, {
  required Net net,
  required PythonPath root,
  required PythonPath? shared,
  required bool wholeRepo,
  required List<String> degraded,
}) async {
  final verdict = Verdict();
  final byLabel = {for (final hold in holds) hold.label: hold};
  final used = <String>{};
  for (final finding in findings) {
    final dep = finding.dep;
    final hold = byLabel[dep.label];
    if (hold != null) {
      used.add(hold.label);
      verdict.cleared.remove(hold.label);
    }
    // A hold is about one version, not about the package.
    if (hold == null ||
        (hold.pinned != dep.pinned && hold.pinned != dep.constraint)) {
      verdict.failing.add(finding);
    } else if (hold.upstream &&
        !await _upstreamHolds(net, hold, dep, root, degraded)) {
      verdict.cleared.add(hold.label);
      verdict.failing.add(
        Finding(
          dep,
          finding.severity,
          finding.latest,
          '${hold.upstreamRepo} no longer pins ${hold.pinned}: drop the '
          'allowlist entry and take the bump',
        ),
      );
    }
  }
  if (wholeRepo) {
    verdict.dead.addAll(
      holds.where((h) => !used.contains(h.label) && h.source != shared),
    );
  }
  return verdict;
}

/// Whether the upstream of a fork still pins what [hold] excuses. Offline it
/// is trusted, and the run counts as degraded.
Future<bool> _upstreamHolds(
  Net net,
  Hold hold,
  Dep dep,
  PythonPath root,
  List<String> degraded,
) async {
  final String? body;
  try {
    final path = PythonPath(
      File(dep.path.text).resolveSymbolicLinksSync(),
    ).relativeTo(PythonPath(Directory(root.text).resolveSymbolicLinksSync()));
    if (path == null) return false;
    body = await net.text(
      'https://raw.githubusercontent.com/${hold.upstreamRepo}/HEAD/$path',
    );
  } on Offline catch (error) {
    degraded.add('${hold.blockedBy} unverified: $error');
    return true;
  }
  if (body == null) return false;
  final scratch = Directory.systemTemp.createTempSync('dep-freshness');
  try {
    final copy = PythonPath(scratch.path) / dep.path.name;
    File(copy.text).writeAsStringSync(body);
    for (final theirs in parseManifest(copy)) {
      if (theirs.label == dep.label) return theirs.current == hold.pinned;
    }
    return false;
  } finally {
    scratch.deleteSync(recursive: true);
  }
}
