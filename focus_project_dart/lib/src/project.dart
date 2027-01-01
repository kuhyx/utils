import 'dart:math';

import 'package:focus_project/src/errors.dart';
import 'package:focus_project/src/json.dart';
import 'package:focus_project/src/trip.dart';
import 'package:focus_project/src/wall_time.dart';
import 'package:python_compat/python_compat.dart';

/// The gates that a project can stand in for.
const List<String> gates = ['leetcode', 'reading', 'tutor'];

/// The two kinds of project, by the name in `projects.json`.
const List<String> projectKinds = [focusKind, interviewKind];

/// A project with one daily target.
const String focusKind = 'focus';

/// The way to a test: a small target in the week, a big one at the weekend.
const String interviewKind = 'interview';

/// The target of an interview project from Monday to Friday.
const int weekdayMinutes = 30;

/// Its target on a Saturday and a Sunday.
const int weekendMinutes = 120;

/// The target of an interview project on [day].
int interviewMinutes(Day day) =>
    day.weekday >= DateTime.saturday ? weekendMinutes : weekdayMinutes;

/// One name for a gate that has two.
String normalizeGate(String gate) => gate == 'book' ? 'reading' : gate;

/// The targets that held up to a day.
class Limits {
  /// What held on [until] and before.
  const Limits({
    required this.until,
    required this.dailyMinutes,
    required this.unlockMinutes,
    this.replaces,
  });

  /// Reads a row of the history in `projects.json`.
  factory Limits.fromJson(Map<String, Object?> row) => Limits(
    until: row.day('until'),
    dailyMinutes: intOf(row.need('daily_minutes')),
    unlockMinutes: intOf(row.need('unlock_minutes')),
    replaces: row['replaces'] == null ? null : row.texts('replaces'),
  );

  /// The last day on which they held.
  final Day until;

  /// The minutes a day asked for.
  final int dailyMinutes;

  /// The minutes that opened the PC.
  final int unlockMinutes;

  /// The gates that were off; null in an old row: the gates of today.
  final List<String>? replaces;

  /// The row in `projects.json`.
  Map<String, Object?> toJson() => {
    'until': '$until',
    'daily_minutes': dailyMinutes,
    'unlock_minutes': unlockMinutes,
    'replaces': ?replaces,
  };
}

/// Work with a first and a last day; at most one is active on a day.
class Project {
  /// See the fields; the registry checks them.
  Project({
    required this.id,
    required this.name,
    required this.start,
    required this.end,
    required this.replaces,
    required this.dailyMinutes,
    required this.unlockMinutes,
    this.subjects = const [],
    this.sitePatterns = const [],
    this.endedOn,
    this.createdMs = 0,
    this.workUrl = '',
    this.history = const [],
    this.kind = focusKind,
    this.testAt,
    this.inviteUrl = '',
    this.trips = const [],
    this.weekendAnswers = const {},
  });

  /// Reads a row of `projects.json`, or throws a [RegistryException].
  factory Project.fromJson(Object? json) {
    try {
      final row = rowOf(json);
      final ended = row['ended_on'];
      final test = row['test_at'];
      String text(String key) =>
          pythonTruthOf(row[key]) ? pythonStrOf(row[key]) : '';
      final kind = text('kind');
      return Project(
        id: pythonStrOf(row.need('id')),
        name: pythonStrOf(row.need('name')),
        start: row.day('start'),
        end: row.day('end'),
        replaces: (row..need('replaces')).texts('replaces'),
        dailyMinutes: intOf(row.need('daily_minutes')),
        unlockMinutes: intOf(row.need('unlock_minutes')),
        subjects: row.texts('subjects'),
        sitePatterns: row.texts('site_patterns'),
        endedOn: pythonTruthOf(ended) ? dayOf(ended) : null,
        createdMs: row.containsKey('created_ms') ? intOf(row['created_ms']) : 0,
        workUrl: text('work_url'),
        history: [
          for (final item in row.rows('history')) Limits.fromJson(rowOf(item)),
        ],
        kind: kind.isEmpty ? focusKind : kind,
        testAt: pythonTruthOf(test) ? _testAt(test) : null,
        inviteUrl: text('invite_url'),
        trips: [
          for (final item in row.rows('trips')) Trip.fromJson(rowOf(item)),
        ],
        weekendAnswers: _answers(row['weekend_answers']),
      );
    } on FormatException catch (error) {
      throw RegistryException(
        'bad project row ${pythonJsonEncode(json)}: ${error.message}',
      );
    }
  }

  static WallTime _testAt(Object? value) =>
      (value is String ? WallTime.tryParse(value) : null) ??
      (throw FormatException('test_at is no time without a zone: $value'));

  static Map<Day, bool> _answers(Object? value) => !pythonTruthOf(value)
      ? const {}
      : byDay({
          for (final MapEntry(:key, :value) in rowOf(value).entries)
            dayOf(key): value is bool
                ? value
                : throw FormatException(
                    'weekend answer for $key is not true/false',
                  ),
        });

  /// [answers] from the first day to the last.
  static Map<Day, bool> byDay(Map<Day, bool> answers) => {
    for (final day in answers.keys.toList()..sort()) day: answers[day]!,
  };

  /// A short name in small letters, for example `meta-2026`.
  final String id;

  /// The name that a person reads.
  final String name;

  /// The first day.
  final Day start;

  /// The day it was planned to end on.
  final Day end;

  /// The gates that stand down, by the names in [gates].
  final List<String> replaces;

  /// The minutes a day asks for; [dailyOn] knows the past.
  final int dailyMinutes;

  /// The minutes that open the PC; [unlockOn] knows the past.
  final int unlockMinutes;

  /// The subjects of the tutor that belong to it.
  final List<String> subjects;

  /// The sites on which its work is done.
  final List<String> sitePatterns;

  /// The last day, if it was ended early.
  final Day? endedOn;

  /// When it was made, in unix milliseconds.
  final int createdMs;

  /// Where the work is done; empty means the first of [sitePatterns].
  final String workUrl;

  /// Earlier targets, oldest first: an edit never changes the past.
  final List<Limits> history;

  /// [focusKind] or [interviewKind].
  final String kind;

  /// When the test is, for an interview; its day is the last day.
  final WallTime? testAt;

  /// The link to the interview.
  final String inviteUrl;

  /// The trips during an interview project.
  final List<Trip> trips;

  /// Whether the weekend of a Saturday is a trip, oldest first.
  final Map<Day, bool> weekendAnswers;

  Limits? _limitsOn(Day day) =>
      history.where((past) => day <= past.until).firstOrNull;

  /// The target that held on [day].
  int dailyOn(Day day) => kind == interviewKind
      ? interviewMinutes(day)
      : _limitsOn(day)?.dailyMinutes ?? dailyMinutes;

  /// The minutes that opened the PC on [day].
  int unlockOn(Day day) {
    final held = _limitsOn(day)?.unlockMinutes ?? unlockMinutes;
    return kind == interviewKind ? min(held, interviewMinutes(day)) : held;
  }

  /// The gates that stood down on [day].
  List<String> replacesOn(Day day) => _limitsOn(day)?.replaces ?? replaces;

  /// The last day on which it is active.
  Day get lastDay => endedOn ?? end;

  /// Whether it is active on [day].
  bool covers(Day day) => start <= day && day <= lastDay;

  /// Whether [gate] stands down on [day].
  bool replacesGate(String gate, Day day) =>
      replacesOn(day).contains(normalizeGate(gate));

  /// This project with other values.
  Project copyWith({
    String? name,
    Day? start,
    Day? end,
    List<String>? replaces,
    int? dailyMinutes,
    int? unlockMinutes,
    List<String>? subjects,
    List<String>? sitePatterns,
    Day? endedOn,
    String? workUrl,
    List<Limits>? history,
    List<Trip>? trips,
    Map<Day, bool>? weekendAnswers,
  }) => Project(
    id: id,
    name: name ?? this.name,
    start: start ?? this.start,
    end: end ?? this.end,
    replaces: replaces ?? this.replaces,
    dailyMinutes: dailyMinutes ?? this.dailyMinutes,
    unlockMinutes: unlockMinutes ?? this.unlockMinutes,
    subjects: subjects ?? this.subjects,
    sitePatterns: sitePatterns ?? this.sitePatterns,
    endedOn: endedOn ?? this.endedOn,
    createdMs: createdMs,
    workUrl: workUrl ?? this.workUrl,
    history: history ?? this.history,
    kind: kind,
    testAt: testAt,
    inviteUrl: inviteUrl,
    trips: trips ?? this.trips,
    weekendAnswers: weekendAnswers ?? this.weekendAnswers,
  );

  /// The row in `projects.json`.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'start': '$start',
    'end': '$end',
    'replaces': replaces,
    'daily_minutes': dailyMinutes,
    'unlock_minutes': unlockMinutes,
    'subjects': subjects,
    'site_patterns': sitePatterns,
    'ended_on': endedOn?.toString(),
    'created_ms': createdMs,
    'work_url': workUrl,
    'history': [for (final past in history) past.toJson()],
    'kind': kind,
    if (kind == interviewKind) ...{
      'test_at': testAt?.toString(),
      'invite_url': inviteUrl,
      'trips': [for (final trip in trips) trip.toJson()],
      'weekend_answers': {
        for (final MapEntry(:key, :value) in weekendAnswers.entries)
          '$key': value,
      },
    },
  };
}
