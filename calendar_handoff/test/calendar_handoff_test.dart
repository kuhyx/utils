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

  test('an event names its steps too', () async {
    await keepInCalendar({
      'read': CalendarEvent.allDay(
        title: 'Read',
        day: DateTime(2027),
        description: 'Takes 20 min.',
        steps: const [HandedStep('Page 1-5', 10), HandedStep('Page 6-9', 10)],
      ),
      'write': CalendarEvent(
        title: 'Write',
        start: DateTime(2027),
        end: DateTime(2027, 1, 1, 1),
        steps: const [HandedStep('One page', 15)],
      ),
    });
    final [read, write] = sent();
    expect(
      (read as Map)['description'],
      'Takes 20 min.\n- 10 min: Page 1-5\n- 10 min: Page 6-9',
    );
    expect((write as Map)['description'], '- 15 min: One page');
  });

  test('no step is longer than 15 minutes, and each has a title', () {
    HandedStep step(String title, int minutes) => HandedStep(title, minutes);
    expect(step('Read', longestStep).minutes, 15);
    expect(() => step('Read', 16), throwsAssertionError);
    expect(() => step('Read', 0), throwsAssertionError);
    expect(() => step('', 5), throwsAssertionError);
  });

  test('two steps of one task cannot have the same title', () {
    final task = HandedTask(
      title: 'Paint',
      steps: [for (var i = 0; i < 2; i++) const HandedStep('Paint', 15)],
    );
    expect(() => giveTasks({'wall': task}), throwsAssertionError);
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

  group('what only Tasks gets', () {
    Map<String, dynamic> given() =>
        (calls.single.arguments as Map).cast<String, dynamic>();

    test('is a task with the days it has', () async {
      await giveTasks({
        'call': HandedTask(
          title: 'Call the owner',
          notes: 'Takes 1 h',
          starts: DateTime(2027, 1, 2, 9),
          deadline: DateTime(2027, 11, 30),
        ),
        'post': const HandedTask(title: 'Send the parcel'),
      });
      expect(calls.single.method, 'give');
      expect(jsonDecode(given()['tasks'] as String), [
        {
          'id': 'call',
          'title': 'Call the owner',
          'notes': 'Takes 1 h',
          'starts': '2027-01-02',
          'deadline': '2027-11-30',
        },
        {'id': 'post', 'title': 'Send the parcel', 'notes': ''},
      ]);
    });

    test('names its steps, one line each', () async {
      await giveTasks({
        'tap': const HandedTask(
          title: 'Change the tap',
          notes: 'The water is off until noon.',
          steps: [HandedStep('Take the old one off', 15), HandedStep('Dry', 5)],
        ),
        'post': const HandedTask(
          title: 'Send the parcel',
          steps: [HandedStep('Go to the post office', 15)],
        ),
      });
      final [tap, post] = jsonDecode(given()['tasks'] as String) as List;
      expect(
        (tap as Map)['notes'],
        'The water is off until noon.\n'
        '- 15 min: Take the old one off\n'
        '- 5 min: Dry',
      );
      expect((post as Map)['notes'], '- 15 min: Go to the post office');
    });

    test('is what others put into the calendar, and since when', () async {
      await giveEventsOfOthers([
        CalendarEvent.allDay(
          title: 'PIT',
          day: DateTime(2027, 3),
          description: '[finanse-duty id=pit v=1]',
        ),
      ], at: DateTime.utc(2027, 1, 2, 9));
      expect(calls.single.method, 'give');
      expect(given()['othersAt'], '2027-01-02T09:00:00.000Z');
      final event =
          (jsonDecode(given()['others'] as String) as List).single as Map;
      expect(event['title'], 'PIT');
      expect(event['description'], '[finanse-duty id=pit v=1]');
      expect(event['start'], DateTime.utc(2027, 3).millisecondsSinceEpoch);
    });

    test('goes nowhere without an Android side', () async {
      messenger.setMockMethodCallHandler(calendarHandoffChannel, null);
      await giveTasks(const {});
      await giveEventsOfOthers(const [], at: DateTime(2027));
      expect(calls, isEmpty);
    });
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
