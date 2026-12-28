/// Hands events to kuhy's own calendar app (repo google-calendar-client), and
/// never to Google Calendar or another one.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The way to the Android side. For tests, which answer in its place.
const calendarHandoffChannel = OptionalMethodChannel(
  'dev.kuhy/calendar_handoff',
);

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

  // `lib/core/handed.dart` of the calendar app reads this.
  Map<String, Object> _toJson([String? id]) => {
    'id': ?id,
    'title': title,
    'start': _time(start),
    'end': _time(end),
    'allDay': allDay,
    'location': location,
    'description': description,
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
/// this app is not signed with the same key.
Future<bool> keepInCalendar(Map<String, CalendarEvent> events) =>
    _send('keep', [
      for (final MapEntry(key: id, value: event) in events.entries)
        event._toJson(id),
    ]);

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

Future<bool> _send(String method, List<Map<String, Object>> events) async =>
    await calendarHandoffChannel.invokeMethod<bool>(method, {
      'events': jsonEncode(events),
    }) ??
    false;
