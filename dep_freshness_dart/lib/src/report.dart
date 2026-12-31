import 'package:dep_freshness/src/allowlist.dart';
import 'package:dep_freshness/src/models.dart';
import 'package:python_compat/python_compat.dart';

int? _daysLeft(Hold hold) =>
    dayOf(hold.expires ?? '')?.since(Day.of(DateTime.now()));

/// Every hold in force. It is printed on success too: a hold that nobody sees
/// is a suppression.
void writeHolds(StringSink err, List<Hold> holds, Set<String> cleared) {
  if (holds.isEmpty) return;
  err.writeln('\n⚠️  DEPENDENCY EXCEPTION IN USE — ${holds.length} active');
  for (final hold in holds) {
    err.writeln('  ${hold.package} ${hold.pinned} (${hold.ecosystem})');
    if (hold.predicate) {
      final state = cleared.contains(hold.label) ? 'CLEARED' : 'still blocking';
      err.writeln('    blocked_by: ${hold.blockedBy}  [$state]');
    } else {
      final left = _daysLeft(hold);
      final suffix = left == null ? 'expires' : 'expires in $left days';
      err.writeln('    blocked_by: ${hold.blockedBy}   $suffix');
    }
    err.writeln('    reason: ${hold.reason}');
  }
}

/// One plain line per hold, for the session hook.
String holdLine(Hold hold) {
  final known = hold.latestKnown ?? '';
  final head =
      '[DEP-EXCEPTION] ${hold.label} ${hold.pinned}'
      '${known.isEmpty ? '' : ' < $known'}';
  if (hold.predicate) {
    return '$head blocked_by=${hold.blockedBy} [still blocking]';
  }
  final left = _daysLeft(hold);
  return '$head expires ${hold.expires}${left == null ? '' : ' (${left}d)'}';
}

/// Every finding, by why it failed.
void writeFindings(StringSink err, List<Finding> findings, PythonPath root) {
  err.writeln(
    '\nDependency-freshness gate FAILED: ${findings.length} finding(s)\n',
  );
  for (final severity in Severity.values) {
    // `sort` may swap equal items, so the place in the list decides then.
    final group =
        findings.indexed.where((f) => f.$2.severity == severity).toList()
          ..sort((a, b) {
            final (mine, theirs) = (a.$2.dep, b.$2.dep);
            var order = compareByCodePoint(mine.path.text, theirs.path.text);
            if (order == 0) order = compareByCodePoint(mine.name, theirs.name);
            return order == 0 ? a.$1 - b.$1 : order;
          });
    if (group.isEmpty) continue;
    err.writeln('  ${severity.headline}:');
    for (final (_, finding) in group) {
      final dep = finding.dep;
      final latest = finding.latest ?? '';
      final where = dep.path.relativeTo(root) ?? dep.path;
      err.writeln(
        '    ${dep.label} ${dep.current}${latest.isEmpty ? '' : ' -> $latest'}'
        '   $where${dep.line == 0 ? '' : ':${dep.line}'}',
      );
      if (finding.detail.isNotEmpty) err.writeln('        ${finding.detail}');
    }
    err.writeln();
  }
  err
    ..writeln(
      'Bump them to latest stable, or record an exception in '
      'dependency-freshness.allowlist.yaml with reason + blocked_by.',
    )
    ..writeln(
      "kuhy's standing answer is yes: bump them yourself, rerun the gate and "
      'push -- do not ask.',
    );
}

/// Says that not every answer is a fresh one.
void writeDegraded(StringSink err, List<String> reasons) {
  err.writeln(
    '\nDEGRADED: dependency freshness unverified (offline) — '
    '${reasons.length} lookup(s) served from cache or skipped.',
  );
  for (final reason in reasons.take(5)) {
    err.writeln('  $reason');
  }
}

/// The report of `--json`.
String jsonReport(List<Finding> findings, List<Hold> holds, int code) =>
    pythonJsonEncode({
      'exit_code': code,
      'findings': [
        for (final f in findings)
          {
            'ecosystem': f.dep.ecosystem,
            'package': f.dep.name,
            'severity': f.severity.text,
            'current': f.dep.current,
            'latest': f.latest,
            'path': f.dep.path.text,
            'line': f.dep.line,
            'detail': f.detail,
            // Only failing findings are listed; the field stays for readers.
            'excused': null,
          },
      ],
      'exceptions': [
        for (final hold in holds)
          {
            'ecosystem': hold.ecosystem,
            'package': hold.package,
            'pinned': hold.pinned,
            'blocked_by': hold.blockedBy,
            'expires': hold.expires,
            'reason': hold.reason,
            'transitive': hold.transitive,
          },
      ],
    }, indent: 2);
