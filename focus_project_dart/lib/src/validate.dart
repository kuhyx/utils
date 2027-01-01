import 'package:focus_project/src/errors.dart';
import 'package:focus_project/src/json.dart';
import 'package:focus_project/src/project.dart';
import 'package:python_compat/python_compat.dart';

/// The longest link that a project may hold.
const int maxUrl = 2000;

/// A project must ask for real work: each gate that stands down costs this.
const int minDailyPerGate = 30;

final RegExp _id = RegExp(r'^[a-z0-9][a-z0-9-]*$');
final RegExp _hidden = RegExp(r'[\p{C}\p{Z}]', unicode: true);
final RegExp _web = RegExp('^https?://([^/?#]+)', caseSensitive: false);

/// The least target of a project that stands in for [replaces].
int dailyFloor(List<String> replaces) =>
    minDailyPerGate * (replaces.isEmpty ? 1 : replaces.length);

void _checkUrl(String url, String label) {
  if (url.isEmpty) return;
  final host = _web.firstMatch(url)?[1];
  final fine =
      host != null &&
      !_hidden.hasMatch(url) &&
      url.runes.length <= maxUrl &&
      (!host.contains(RegExp(r'[\[\]]')) || Uri.tryParse(url) != null);
  if (!fine) {
    throw FocusProjectException(
      '$label must be an http(s) URL without spaces (or empty)',
    );
  }
}

/// The Saturdays of the weekends before the test of [project].
List<Day> saturdaysOf(Project project) {
  final test = project.testAt;
  if (test == null) return const [];
  final start = project.start;
  return [
    for (
      var day = start + (DateTime.saturday - start.weekday) % 7;
      day < test.day;
      day += 7
    )
      day,
  ];
}

/// Throws a [FocusProjectException] unless the interview fields make sense.
void checkInterview(Project project) {
  if (!projectKinds.contains(project.kind)) {
    throw FocusProjectException(
      'kind must be one of ${reprOfAll(projectKinds)}',
    );
  }
  _checkUrl(project.inviteUrl, 'invite_url');
  final test = project.testAt;
  if (project.kind == focusKind) {
    if (test != null ||
        project.inviteUrl.isNotEmpty ||
        project.trips.isNotEmpty ||
        project.weekendAnswers.isNotEmpty) {
      throw const FocusProjectException(
        "test_at, invite_url, trips, weekend_answers need kind='interview'",
      );
    }
    return;
  }
  if (test == null) {
    throw const FocusProjectException(
      'an interview needs test_at as a naive local datetime',
    );
  }
  if (project.end != test.day) {
    throw FocusProjectException('end must be the test day ${test.day}');
  }
  if (project.dailyMinutes < weekdayMinutes) {
    throw const FocusProjectException(
      'daily_minutes must be at least $weekdayMinutes',
    );
  }
  for (final trip in project.trips) {
    if (trip.end < trip.start || trip.start > test.day) {
      throw FocusProjectException(
        'trip ${trip.start}..${trip.end} must start by the test day',
      );
    }
  }
  final weekends = saturdaysOf(project);
  for (final day in project.weekendAnswers.keys) {
    if (!weekends.contains(day)) {
      throw FocusProjectException(
        '$day is not a weekend inside the project before the test day',
      );
    }
  }
}

/// Throws a [FocusProjectException] unless [project] may be stored.
void checkProject(Project project) {
  _checkUrl(project.workUrl, 'work_url');
  void must(bool fine, String message) {
    if (!fine) throw FocusProjectException(message);
  }

  must(
    _id.hasMatch(project.id),
    'id ${pythonReprOf(project.id)} must be a lowercase slug',
  );
  must(pythonStrip(project.name).isNotEmpty, 'name must not be blank');
  must(project.end >= project.start, 'end is before start');
  must(
    project.replaces.isNotEmpty && project.replaces.every(gates.contains),
    'replaces must be a non-empty subset of gates ${reprOfAll(gates)}',
  );
  checkInterview(project);
  final floor = dailyFloor(project.replaces);
  must(
    project.kind != focusKind || project.dailyMinutes >= floor,
    'daily_minutes must be at least $floor '
    '($minDailyPerGate per replaced gate)',
  );
  must(
    project.unlockMinutes >= 0 && project.unlockMinutes <= project.dailyMinutes,
    'unlock_minutes must be within 0..daily_minutes',
  );
}
