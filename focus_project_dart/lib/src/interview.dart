import 'dart:io';

import 'package:focus_project/src/errors.dart';
import 'package:focus_project/src/evidence.dart';
import 'package:focus_project/src/json.dart';
import 'package:focus_project/src/milestones.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:focus_project/src/trip.dart';
import 'package:focus_project/src/validate.dart';
import 'package:focus_project/src/wall_time.dart';
import 'package:python_compat/python_compat.dart';

// What a caller may record; `check` and `answer` rows are written here only.
const Map<String, List<String>> _accepted = {
  'rules': ['file'],
  'mock': ['score'],
  'slot': ['slot', 'slot_confirm'],
  'phone': ['tap'],
};

/// Changes to an interview project: each only makes it stricter.
extension InterviewEditing on FocusProjects {
  WallTime _at(DateTime? now) => now == null ? wallNow : WallTime.of(now);

  Project _interview(List<Project> projects, String id) {
    final project = projects[indexOf(projects, id)];
    if (project.kind == interviewKind) return project;
    throw FocusProjectException(
      '${pythonReprOf(id)} is not an interview project (no milestones)',
    );
  }

  /// Announces a trip from [start] to [end]; it may only grow.
  Future<Project> addTrip(String id, Day start, Day end, {DateTime? now}) {
    final stamp = _at(now).ms;
    return edit((projects) {
      final project = _interview(projects, id);
      final changed = project.copyWith(
        trips: withTrip(project.trips, Trip(start, end, enteredMs: stamp)),
      );
      checkInterview(changed);
      return projects[indexOf(projects, id)] = changed;
    });
  }

  /// Says whether the weekend of [saturday] is a trip; a yes stays a yes.
  Future<Project> answerWeekend(
    String id,
    Day saturday, {
    required bool trip,
    DateTime? now,
  }) {
    final stamp = _at(now);
    return edit((projects) {
      final project = _interview(projects, id);
      if (!saturdaysOf(project).contains(saturday)) {
        throw FocusProjectException(
          '$saturday is not a weekend of ${pythonReprOf(id)} '
          'before its test day',
        );
      }
      final answers = project.weekendAnswers;
      if (answers[saturday] == trip) return project;
      if (answers[saturday] ?? false) {
        throw const FocusProjectException(
          'a trip answer may only get stricter: it stays True',
        );
      }
      if (!trip && project.trips.any((away) => away.covers(saturday))) {
        throw FocusProjectException(
          'an announced trip covers $saturday: '
          'it cannot be a no-trip weekend',
        );
      }
      // The row comes first: a crash between the two leaves the question open,
      // and never an answer without a time.
      appendEvidence(id, 'trip_ask:$saturday', 'answer', trip, stamp);
      return projects[indexOf(projects, id)] = project.copyWith(
        weekendAnswers: Project.byDay({...answers, saturday: trip}),
      );
    });
  }

  /// Adds evidence for a milestone, or throws a [FocusProjectException].
  ///
  /// The kinds: `file` (rules, a copy of [file]), `tap` (phone), `score`
  /// (mock), `slot` (an ISO time) and `slot_confirm` (slot), `phone_check`
  /// (`{plan, due, seen_ms}` for the milestone `phone`, from the tutor).
  Evidence recordEvidence(
    String id,
    String milestone,
    String kind, {
    Object? value,
    File? file,
    DateTime? now,
  }) {
    final stamp = _at(now);
    final project = _interview(list(), id);
    final name = pythonReprOf(milestone);
    final List<String> accepted;
    if (milestone == 'phone') {
      accepted = const ['phone_check'];
    } else {
      if (!milestonesAt(project, stamp).any((item) => item.id == milestone)) {
        throw FocusProjectException(
          '$name is not a milestone of ${pythonReprOf(id)}',
        );
      }
      accepted = _accepted[milestone.split(':').first] ?? const [];
    }
    if (!accepted.contains(kind)) {
      throw FocusProjectException(
        '$name takes evidence kinds ${reprOfAll(accepted)}, '
        'not ${pythonReprOf(kind)}',
      );
    }
    final stored = kind == 'file'
        ? _storedFile(id, file, stamp)
        : _checkedValue(kind, value);
    return appendEvidence(id, milestone, kind, stored, stamp);
  }

  String _storedFile(String id, File? source, WallTime stamp) {
    if (source == null || !source.existsSync() || source.lengthSync() == 0) {
      throw const FocusProjectException('a non-empty file is required');
    }
    return storeEvidenceFile(id, source, stamp);
  }
}

Object _checkedValue(String kind, Object? value) {
  Never refuse(String message) => throw FocusProjectException(message);
  int count(Object? value, String label) => value is int && value >= 0
      ? value
      : refuse('$label must be a non-negative integer');
  switch (kind) {
    case 'score':
      return value is num && value.isFinite && value >= 0
          ? value
          : refuse('a score must be a finite, non-negative number');
    case 'slot':
      final moment = value is String ? WallTime.tryParse(value) : null;
      return moment?.toString() ??
          refuse('slot must be a naive local ISO datetime');
    case 'phone_check':
      if (value is! Map<String, Object?> || value['plan'] is! bool) {
        refuse('phone_check needs {plan: bool, due: int, seen_ms: int}');
      }
      return {
        'plan': value['plan'],
        'due': count(value['due'], 'due'),
        'seen_ms': count(value['seen_ms'], 'seen_ms'),
      };
    case 'slot_confirm' when value != null && value != true && value != 1:
      refuse('slot_confirm is a tap: value True');
  }
  return true;
}
