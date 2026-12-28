import 'dart:convert';

import 'package:calendar_handoff/calendar_handoff.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final calls = <MethodCall>[];
  bool? answer;

  setUp(() {
    calls.clear();
    answer = true;
    messenger.setMockMethodCallHandler(calendarHandoffChannel, (call) async {
      calls.add(call);
      return answer;
    });
  });
  tearDown(
    () => messenger.setMockMethodCallHandler(calendarHandoffChannel, null),
  );

  List<dynamic> sent() =>
      jsonDecode((calls.single.arguments as Map)['events'] as String)
          as List<dynamic>;

  final slot = CalendarEvent(
    title: 'Research',
    start: DateTime(2027, 1, 2, 9),
    end: DateTime(2027, 1, 2, 13),
    location: 'Home',
    description: 'One task first',
    weeklyUntil: DateTime(2027, 9, 30),
  );

  test('adds events with their times and their weeks', () async {
    expect(await addToCalendar([slot]), isTrue);
    expect(calls.single.method, 'add');
    final last = DateTime(2027, 9, 30, 23, 59, 59).toUtc().toIso8601String();
    expect(sent(), [
      {
        'title': 'Research',
        'start': slot.start.millisecondsSinceEpoch,
        'end': slot.end.millisecondsSinceEpoch,
        'allDay': false,
        'location': 'Home',
        'description': 'One task first',
        'rule':
            'FREQ=WEEKLY;UNTIL='
            '${last.split('.').first.replaceAll(RegExp('[-:]'), '')}Z',
      },
    ]);
  });

  test('a whole day is counted in UTC', () async {
    await addToCalendar([
      CalendarEvent.allDay(
        title: 'Trip',
        day: DateTime(2027, 1, 31, 15),
        days: 2,
        weeklyUntil: DateTime(2027, 3, 5),
      ),
    ]);
    final event = sent().single as Map<String, dynamic>;
    expect(event['start'], DateTime.utc(2027, 1, 31).millisecondsSinceEpoch);
    expect(event['end'], DateTime.utc(2027, 2, 2).millisecondsSinceEpoch);
    expect(event['allDay'], isTrue);
    expect(event['rule'], 'FREQ=WEEKLY;UNTIL=20270305');
  });

  test('keeps events by the ids of the app', () async {
    expect(
      await keepInCalendar({
        'due ZUS': CalendarEvent.allDay(title: 'ZUS', day: DateTime(2027)),
      }),
      isTrue,
    );
    expect(calls.single.method, 'keep');
    final event = sent().single as Map<String, dynamic>;
    expect(event['id'], 'due ZUS');
    expect(event.containsKey('rule'), isFalse);
  });

  test('says which trip an event is', () async {
    await addToCalendar([
      CalendarEvent(
        title: 'To work',
        start: DateTime(2027),
        end: DateTime(2027, 1, 1, 1),
        trip: 'osmtransit://trip?mode=walk',
      ),
    ]);
    final event = sent().single as Map<String, dynamic>;
    expect(event['trip'], 'osmtransit://trip?mode=walk');
  });

  test('says no when the calendar app is missing', () async {
    answer = false;
    expect(await addToCalendar([slot]), isFalse);
  });

  test('says no where there is no Android side', () async {
    messenger.setMockMethodCallHandler(calendarHandoffChannel, null);
    expect(await addToCalendar([slot]), isFalse);
    expect(await keepInCalendar(const {}), isFalse);
  });

  group('a to-do that Tasks asks for', () {
    late String? waiting;
    final opened = <String>[];

    setUp(() {
      opened.clear();
      messenger.setMockMethodCallHandler(
        calendarHandoffChannel,
        (call) async => call.method == 'todo' ? waiting : null,
      );
    });
    tearDown(() => calendarHandoffChannel.setMethodCallHandler(null));

    Future<void> ask(String method, String id) =>
        messenger.handlePlatformMessage(
          calendarHandoffChannel.name,
          calendarHandoffChannel.codec.encodeMethodCall(MethodCall(method, id)),
          null,
        );

    test('opens when it started the app', () async {
      waiting = 'due ZUS';
      await listenForTodo(opened.add);
      expect(opened, ['due ZUS']);
    });

    test('opens while the app runs, and nothing else does', () async {
      waiting = null;
      await listenForTodo(opened.add);
      expect(opened, isEmpty);
      await ask('todo', 'step PIT-36');
      await ask('other', 'x');
      expect(opened, ['step PIT-36']);
    });

    test('never comes where there is no Android', () async {
      messenger.setMockMethodCallHandler(calendarHandoffChannel, null);
      await listenForTodo(opened.add);
      expect(opened, isEmpty);
    });
  });
}
