import 'package:focus_project/src/errors.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:focus_project/src/trip.dart';
import 'package:focus_project/src/validate.dart';
import 'package:focus_project/src/wall_time.dart';
import 'package:python_compat/python_compat.dart';

/// An edited project, and the first day on which its new targets hold.
typedef Update = ({Project project, Day effectiveFrom});

bool _same(List<String>? a, List<String>? b) =>
    a == b ||
    (a != null &&
        b != null &&
        a.length == b.length &&
        a.indexed.every((item) => b[item.$1] == item.$2));

List<String> _gateNames(List<String> names) =>
    names.map(normalizeGate).toSet().toList();

/// Makes, ends and edits projects.
extension ProjectEditing on FocusProjects {
  /// Adds a project, or throws a [FocusProjectException].
  ///
  /// The kind [interviewKind] takes [testAt], whose day must be [end],
  /// [inviteUrl], [trips] and [weekendAnswers].
  Future<Project> create(
    String id, {
    required String name,
    required Day start,
    required Day end,
    required List<String> replaces,
    required int dailyMinutes,
    required int unlockMinutes,
    List<String> subjects = const [],
    List<String> sitePatterns = const [],
    String workUrl = '',
    String kind = focusKind,
    WallTime? testAt,
    String inviteUrl = '',
    List<Trip> trips = const [],
    Map<Day, bool> weekendAnswers = const {},
  }) async {
    final createdMs = clock().millisecondsSinceEpoch;
    final project = Project(
      id: id,
      name: name,
      start: start,
      end: end,
      replaces: _gateNames(replaces),
      dailyMinutes: dailyMinutes,
      unlockMinutes: unlockMinutes,
      subjects: subjects,
      sitePatterns: sitePatterns,
      workUrl: workUrl,
      createdMs: createdMs,
      kind: kind,
      testAt: testAt,
      inviteUrl: inviteUrl,
      trips: [
        for (final trip in trips)
          if (trip.enteredMs != 0)
            trip
          else
            Trip(trip.start, trip.end, enteredMs: createdMs),
      ],
      weekendAnswers: Project.byDay(weekendAnswers),
    );
    checkProject(project);
    return await edit((projects) {
      for (final other in projects) {
        if (other.id == id) {
          throw FocusProjectException(
            'project ${pythonReprOf(id)} already exists',
          );
        }
        if (_overlap(project, other)) {
          throw FocusProjectException(
            'project overlaps ${pythonReprOf(other.id)} '
            '(${other.start}..${other.lastDay})',
          );
        }
      }
      projects.add(project);
      return project;
    });
  }

  /// Ends a project early: [day] is its last day, today or later.
  ///
  /// An end in the past would wipe out a day that was too short, and the lock
  /// that it caused.
  Future<Project> end(String id, Day day) => edit((projects) {
    final at = indexOf(projects, id);
    final project = projects[at];
    final name = pythonReprOf(id);
    if (project.endedOn != null) {
      throw FocusProjectException(
        'project $name already ended on ${project.endedOn}',
      );
    }
    if (day < project.start) {
      throw FocusProjectException(
        'cannot end $name before its start ${project.start}',
      );
    }
    if (day < today) {
      throw FocusProjectException('cannot end $name in the past ($day)');
    }
    return projects[at] = project.copyWith(
      endedOn: day < project.end ? day : project.end,
    );
  });

  /// Edits a project that is not over, or throws a [FocusProjectException].
  ///
  /// An edit never asks less of today. A lower target, or one more gate in
  /// [replaces], holds from tomorrow, and with it the whole edit. All else
  /// holds from today. The start of a project that runs cannot move.
  Future<Update> update(
    String id, {
    String? name,
    Day? start,
    Day? end,
    List<String>? replaces,
    int? dailyMinutes,
    int? unlockMinutes,
    List<String>? subjects,
    List<String>? sitePatterns,
    String? workUrl,
    Day? today,
  }) async {
    final now = today ?? this.today;
    var from = now;
    final project = await edit((projects) {
      final at = indexOf(projects, id);
      final old = projects[at];
      _checkEdit(old, start: start, end: end, today: now);
      final done = _schedule(
        old,
        old.copyWith(
          name: name,
          start: start,
          end: end,
          replaces: replaces == null ? null : _gateNames(replaces),
          dailyMinutes: dailyMinutes,
          unlockMinutes: unlockMinutes,
          subjects: subjects,
          sitePatterns: sitePatterns,
          workUrl: workUrl,
        ),
        now,
      );
      checkProject(done.project);
      for (final other in projects) {
        if (other.id != id && _overlap(done.project, other)) {
          throw FocusProjectException(
            'project overlaps ${pythonReprOf(other.id)}',
          );
        }
      }
      from = done.effectiveFrom;
      return projects[at] = done.project;
    });
    return (project: project, effectiveFrom: from);
  }
}

bool _overlap(Project a, Project b) =>
    a.start <= b.lastDay && b.start <= a.lastDay;

void _checkEdit(
  Project project, {
  required Day? start,
  required Day? end,
  required Day today,
}) {
  final name = pythonReprOf(project.id);
  if (project.endedOn != null) {
    throw FocusProjectException('project $name ended on ${project.endedOn}');
  }
  if (project.lastDay < today) {
    throw FocusProjectException(
      'project $name is over (ended ${project.lastDay})',
    );
  }
  if (start != null &&
      start != project.start &&
      (today > project.start || today > start)) {
    throw FocusProjectException(
      'cannot move start of a started project (${project.start})',
    );
  }
  if (end != null && end < today) {
    throw FocusProjectException('end $end is in the past');
  }
}

bool _asksTheSame(Limits held, Project project) =>
    held.dailyMinutes == project.dailyMinutes &&
    held.unlockMinutes == project.unlockMinutes &&
    _same(held.replaces, project.replaces);

Limits _heldOn(Project project, Day day) => Limits(
  until: day,
  dailyMinutes: project.dailyOn(day),
  unlockMinutes: project.unlockOn(day),
  replaces: project.replacesOn(day),
);

bool _asksLess(Limits held, Project project) =>
    project.dailyMinutes < held.dailyMinutes ||
    project.unlockMinutes < held.unlockMinutes ||
    !project.replaces.every(held.replaces!.contains);

/// Gives the edit its day: one that asks less waits for tomorrow.
Update _schedule(Project old, Project edited, Day today) {
  if (old.dailyMinutes == edited.dailyMinutes &&
      old.unlockMinutes == edited.unlockMinutes &&
      _same(old.replaces, edited.replaces)) {
    return (project: edited, effectiveFrom: today);
  }
  final waits = today >= old.start && _asksLess(_heldOn(old, today), edited);
  final first = waits ? today + 1 : today;
  final last = first - 1;
  final held = _heldOn(old, last);
  final history = [
    for (final past in old.history)
      if (past.until < first) past,
  ];
  if (last >= old.start &&
      !_asksTheSame(held, edited) &&
      history.lastOrNull?.until != last) {
    history.add(held);
  }
  return (project: edited.copyWith(history: history), effectiveFrom: first);
}
