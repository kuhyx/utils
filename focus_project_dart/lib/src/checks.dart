import 'package:focus_project/src/evidence.dart';
import 'package:focus_project/src/json.dart';
import 'package:focus_project/src/milestones.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:focus_project/src/wall_time.dart';

/// How long before its time a phone milestone is checked.
const Duration checkWindow = Duration(hours: 24);

const int _dayMs = 24 * 3600 * 1000;

/// The checks that no person ticks off.
extension MilestoneChecks on FocusProjects {
  /// Checks the phone for the open milestones of the project [id].
  ///
  /// It returns the answer for each one it checked: those whose time is less
  /// than [checkWindow] away and that are not done. Only an answer that changed
  /// is stored; the status reads the stored ones and never checks by itself.
  Map<String, bool?> runChecks(String id, {DateTime? now}) {
    final stamp = now == null ? wallNow : WallTime.of(now);
    final projects = list();
    final project = projects[indexOf(projects, id)];
    final open = [
      for (final item in milestonesAt(project, stamp))
        if (item.id.startsWith('phone:') &&
            !item.completed &&
            stamp >= item.due - checkWindow)
          item.id,
    ];
    if (open.isEmpty) return const {};
    final answer = _phoneReady(project, stamp);
    final rows = evidenceOf(id);
    for (final milestone in open) {
      final (:latest, :seen, passedMs: _) = rows.checksOf(milestone);
      if (answer != latest && (answer != null || seen)) {
        appendEvidence(id, milestone, 'check', answer, stamp);
      }
    }
    return {for (final milestone in open) milestone: answer};
  }

  bool? _phoneReady(Project project, WallTime now) {
    try {
      return (phoneCheck ?? lastPhoneReport)(project, now);
    } on Object catch (error) {
      log('phone check source failed: $error');
      return null;
    }
  }

  /// What the last report of the tutor says; null if it is older than a day.
  ///
  /// The phone is ready if it has a plan and cards to learn, and if the tutor
  /// saw it in the day before the report.
  bool? lastPhoneReport(Project project, WallTime now) {
    final report = evidenceOf(project.id).lastOf('phone', 'phone_check');
    if (report == null) {
      log('phone check: no tutor report for ${project.id}');
      return null;
    }
    final age = now.ms - report.ms;
    if (age < 0 || age > _dayMs) {
      log('phone check: tutor report for ${project.id} is stale or ahead');
      return null;
    }
    try {
      final value = rowOf(report.value);
      return value.need('plan') == true &&
          intOf(value.need('due')) > 0 &&
          report.ms - intOf(value.need('seen_ms')) <= _dayMs;
    } on FormatException {
      return false;
    }
  }
}
