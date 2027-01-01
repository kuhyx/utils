import 'package:focus_project/src/interval.dart';
import 'package:focus_project/src/ledger.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:python_compat/python_compat.dart';

/// The accepted submissions in the ledger of leetcode-guard.
extension LeetcodeSource on FocusProjects {
  /// When something was accepted; none for a project that has no LeetCode.
  ///
  /// Only signed rows count. Throws for a ledger that is broken.
  List<double> submissionTimes(Project project) {
    if (!project.sitePatterns.any(
      (pattern) => pattern.toLowerCase().contains('leetcode'),
    )) {
      return const [];
    }
    final key = signingKey();
    if (key == null) {
      log('leetcode source: no signing key, contributes 0');
      return const [];
    }
    return [
      for (final row in readLedger(leetcodeLedger))
        if (row is Map<String, Object?> &&
            row['kind'] == 'credit' &&
            pythonStrOf(row['entry_id']).startsWith('ac:') &&
            rowIsGenuine(row, key))
          if (row['detail'] case {'submitted_at': final Object at})
            ?pythonFloatOf(at),
    ];
  }

  /// A heartbeat for each submission: it says that work was done, not how long.
  List<Interval> leetcodeIntervals(Project project) => [
    for (final time in submissionTimes(project)) heartbeatInterval(time),
  ];
}
