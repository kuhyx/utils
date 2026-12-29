/// Hands events to kuhy's own calendar app (repo google-calendar-client), and
/// never to Google Calendar or another one. What there is to do goes to his
/// Tasks app (repo universal-todo-lock) too, straight from this app.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The way to the Android side. For tests, which answer in its place.
const calendarHandoffChannel = OptionalMethodChannel(
  'dev.kuhy/calendar_handoff',
);

/// The most minutes of a [HandedStep]. kuhy, 2026-12-29: every task of every
/// app consists of subtasks of which the smallest "is NO LONGER than 15
/// minutes", so that each task goes on on an office day too.
const longestStep = 15;

/// A subtask, done in one go: something to do in at most [longestStep]
/// minutes, worst case.
@immutable
class HandedStep {
  /// Creates it. Cut what takes longer into several, each with a [title] of its
  /// own that says what to do.
  const HandedStep(this.title, this.minutes)
    : assert(title != '', 'A step says what to do'),
      assert(
        minutes > 0 && minutes <= longestStep,
        'A step takes 1 to 15 minutes: cut it into smaller ones',
      );

  /// What to do. The Tasks app knows the step by it: it is the same each time,
  /// and no other step of the task has it.
  final String title;

  /// How long it takes at most.
  final int minutes;
}

/// [text] with a line for each of [steps], as `_step` in `app/lib/tasks.dart`
/// of the Tasks app reads them.
String _withSteps(String text, List<HandedStep> steps) {
  assert(
    {for (final step in steps) step.title}.length == steps.length,
    'Two steps have the same title',
  );
  return [
    if (text.isNotEmpty) text,
    for (final HandedStep(:title, :minutes) in steps) '- $minutes min: $title',
  ].join('\n');
}

/// An event for the calendar app.
@immutable
class CalendarEvent {
  /// An event from [start] to [end], in local time.
  const CalendarEvent({
    required this.title,
    required this.start,
    required this.end,
    this.location = '',
    this.description = '',
    this.weeklyUntil,
    this.trip = '',
    this.steps = const [],
  }) : allDay = false;

  /// An event that takes the whole of [day], and [days] in all.
  CalendarEvent.allDay({
    required this.title,
    required DateTime day,
    int days = 1,
    this.location = '',
    this.description = '',
    this.weeklyUntil,
    this.trip = '',
    this.steps = const [],
  }) : allDay = true,
       start = DateTime(day.year, day.month, day.day),
       end = DateTime(day.year, day.month, day.day + days);

  /// What it is called.
  final String title;

  /// When it starts, in local time.
  final DateTime start;

  /// When it ends; midnight after the last day of [allDay].
  final DateTime end;

  /// Whether it takes whole days.
  final bool allDay;

  /// Where it is.
  final String location;

  /// Its text.
  final String description;

  /// The last day on which it comes back, a week after the one before; null
  /// when it happens once.
  final DateTime? weeklyUntil;

  /// The trip it is, as the link of a `TripRoute` (package `trip_map`): the
  /// calendar app shows its map. Empty when it is none.
  final String trip;

  /// What is left to do, when it is a task of more than [longestStep] minutes.
  final List<HandedStep> steps;

  // `lib/core/handed.dart` of the calendar app reads this.
  Map<String, Object> _toJson([String? id]) => {
    'id': ?id,
    'title': title,
    'start': _time(start),
    'end': _time(end),
    'allDay': allDay,
    'location': location,
    'description': _withSteps(description, steps),
    if (weeklyUntil case final last?) 'rule': 'FREQ=WEEKLY;UNTIL=${_end(last)}',
    if (trip.isNotEmpty) 'trip': trip,
  };

  // Android counts whole days in UTC, whatever the time zone of the phone.
  int _time(DateTime time) =>
      (allDay ? DateTime.utc(time.year, time.month, time.day) : time)
          .millisecondsSinceEpoch;

  // Google wants a day for whole days and the last moment in UTC for others.
  String _end(DateTime last) {
    String two(int number) => '$number'.padLeft(2, '0');
    String day(DateTime time) =>
        '${time.year}${two(time.month)}${two(time.day)}';
    if (allDay) return day(last);
    final time = DateTime(last.year, last.month, last.day, 23, 59, 59).toUtc();
    return '${day(time)}T${two(time.hour)}${two(time.minute)}'
        '${two(time.second)}Z';
  }
}

/// Opens the calendar app with [events] filled in, for the user to add them
/// there with one tap. False when it is not on this device: say so then, and
/// never open another calendar instead.
Future<bool> addToCalendar(List<CalendarEvent> events) =>
    _send('add', [for (final event in events) event._toJson()]);

/// Makes the calendar app hold exactly [events] of this app, without a tap:
/// it adds the new ones, changes the known ones and deletes those that are
/// gone. The keys are this app's own ids, the same each time. An event that
/// is kept happens once. False when the calendar app is not on this device or
/// this app is not signed with the same key. The Tasks app gets the same list
/// from this app itself, whatever the calendar says.
Future<bool> keepInCalendar(Map<String, CalendarEvent> events) =>
    _send('keep', [
      for (final MapEntry(key: id, value: event) in events.entries)
        event._toJson(id),
    ]);

/// Something to do that has no place in the calendar, for [giveTasks].
@immutable
class HandedTask {
  /// Creates it. When it takes more than [longestStep] minutes, [steps] says
  /// how it is done. For a shorter one a line `Takes 10 min` in [notes] is
  /// enough.
  const HandedTask({
    required this.title,
    this.notes = '',
    this.starts,
    this.deadline,
    this.steps = const [],
  });

  /// What to do.
  final String title;

  /// What there is to know about it.
  final String notes;

  /// The first day it can be done, if there is one.
  final DateTime? starts;

  /// The last day for it, if there is one.
  final DateTime? deadline;

  /// What is left to do, the first one first.
  final List<HandedStep> steps;

  // `jobsOf` in `app/lib/tasks.dart` of the Tasks app reads this.
  Map<String, Object> _toJson(String id) => {
    'id': id,
    'title': title,
    'notes': _withSteps(notes, steps),
    'starts': ?_day(starts),
    'deadline': ?_day(deadline),
  };

  static String? _day(DateTime? time) =>
      time?.toIso8601String().substring(0, 10);
}

/// Gives the Tasks app exactly [tasks], which are not in the calendar. The keys
/// are this app's own ids, the same each time; [listenForTodo] gives them back.
/// He can choose other days for them there: those stay on this device.
Future<void> giveTasks(Map<String, HandedTask> tasks) => _give({
  'tasks': jsonEncode([
    for (final MapEntry(key: id, value: task) in tasks.entries)
      task._toJson(id),
  ]),
});

/// Gives the Tasks app exactly [events], which something else than this app
/// puts into the calendar, as they were [at] that time. The Tasks app knows
/// them there by their descriptions and takes the newer list of the two.
Future<void> giveEventsOfOthers(
  List<CalendarEvent> events, {
  required DateTime at,
}) => _give({
  'others': jsonEncode([for (final event in events) event._toJson()]),
  'othersAt': at.toUtc().toIso8601String(),
});

/// Calls [open] with the key of an event of [keepInCalendar] when kuhy's Tasks
/// app asks this one to show it: at once if that started this app, and each
/// time it asks while this app runs. The key may be of something that is done
/// by now. The activity needs an intent filter for `com.kuhy.OPEN_TODO`, see
/// the README.
Future<void> listenForTodo(void Function(String key) open) async {
  calendarHandoffChannel.setMethodCallHandler((call) async {
    if (call.method == 'todo') open(call.arguments as String);
  });
  try {
    final first = await calendarHandoffChannel.invokeMethod<String>('todo');
    if (first != null) open(first);
  } on MissingPluginException {
    // Not on Android: nothing asks there.
  }
}

Future<void> _give(Map<String, String> what) =>
    calendarHandoffChannel.invokeMethod<void>('give', what);

Future<bool> _send(String method, List<Map<String, Object>> events) async =>
    await calendarHandoffChannel.invokeMethod<bool>(method, {
      'events': jsonEncode(events),
    }) ??
    false;
