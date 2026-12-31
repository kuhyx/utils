import 'dart:convert';
import 'dart:io';

import 'package:holds/holds.dart';
import 'package:holds/src/rules.dart';
import 'package:holds/src/wall.dart';
import 'package:test/test.dart';

/// The tests of `../holds/holds/tests/test_api.py`, one for one.
final DateTime now = DateTime(2026, 11, 3, 21);
final DateTime wed = DateTime(2026, 11, 4, 17);
final DateTime wedEnd = DateTime(2026, 11, 4, 20);
const String reason = 'HackerRank proctored test';

Matcher refuses(String text) => throwsA(
  isA<HoldsException>().having((e) => e.message, 'message', contains(text)),
);

DateTime real(Duration delta) {
  final t = DateTime.now().add(delta);
  return DateTime(t.year, t.month, t.day, t.hour, t.minute);
}

Map<String, String> row(String start, String end, [String id = 'a']) => {
  'id': id,
  'start': start,
  'end': end,
  'reason': 'some long reason',
  'created': '2026-11-01T10:00:00',
};

void main() {
  late Directory tmp;
  late File file;
  late List<String> logged;
  late Holds holds;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('holds_test');
    file = File('${tmp.path}/state/holds.json');
    logged = [];
    holds = Holds(file: file, log: logged.add);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void seed(String content) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  test('add, then active up to but not including the end', () {
    final hold = holds.add(wed, wedEnd, reason, now: now);
    expect(hold.id, '20261104T1700-hackerrank-proctored-test');
    expect(hold.created, now);
    expect(holds.active(now: wed.subtract(const Duration(minutes: 1))), isNull);
    expect(holds.active(now: wed), hold);
    expect(holds.active(now: DateTime(2026, 11, 4, 19, 59)), hold);
    expect(holds.active(now: wedEnd), isNull);
    final stored = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final first = (stored['holds'] as List).first as Map;
    expect(first['start'], '2026-11-04T17:00');
    expect(first['created'], '2026-11-03T21:00:00');
  });

  test('covers ignores the gate in v1', () {
    holds.add(wed, wedEnd, reason, now: now);
    expect(holds.covers('focus-guard', now: wed), isTrue);
    expect(holds.covers('diet-guard', now: wedEnd), isFalse);
  });

  test('the real clock is the default', () {
    expect(holds.active(), isNull);
    expect(holds.nextChange(), isNull);
    expect(holds.covers('x'), isFalse);
    expect(
      () => holds.add(
        real(const Duration(minutes: 5)),
        real(const Duration(hours: 1)),
        reason,
      ),
      refuses('30 min'),
    );
  });

  test('UTC times become local ones', () {
    final hold = holds.add(
      wed.toUtc(),
      wed.toUtc().add(const Duration(hours: 3)),
      reason,
      now: now.toUtc(),
    );
    expect(hold.start, wed);
    expect(holds.active(now: wed.toUtc().add(const Duration(hours: 1))), hold);
  });

  test('nextChange: the start, the end, the next start, null', () {
    final first = holds.add(wed, wedEnd, reason, now: now);
    final second = holds.add(
      DateTime(2026, 11, 5),
      DateTime(2026, 11, 5, 14, 30),
      'fallback window',
      now: now,
    );
    expect(holds.nextChange(now: now), first.start);
    expect(holds.nextChange(now: wed), first.end);
    expect(holds.nextChange(now: wedEnd), second.start);
    expect(holds.nextChange(now: DateTime(2026, 11, 6)), isNull);
  });

  group('add refuses', () {
    final cases = [
      (wed, wed.add(const Duration(hours: 15, minutes: 1)), reason, '15 h'),
      (wed, wed, reason, 'after start'),
      (
        now.add(const Duration(minutes: 29)),
        now.add(const Duration(hours: 2)),
        reason,
        '30 min',
      ),
      (wed, wedEnd, 'too short', '10 char'),
      (wed, wedEnd, '   padded   ', '10 char'),
      (wed.add(const Duration(seconds: 5)), wedEnd, reason, 'whole minutes'),
    ];
    for (final (index, (start, end, why, text)) in cases.indexed) {
      test('case $index: $text', () {
        expect(() => holds.add(start, end, why, now: now), refuses(text));
        expect(holds.active(now: start), isNull);
      });
    }
  });

  test('the exact limits pass', () {
    final start = now.add(const Duration(minutes: 30));
    holds.add(start, start.add(const Duration(hours: 15)), reason, now: now);
  });

  test('an overlap is refused, touching is fine', () {
    holds.add(wed, wedEnd, reason, now: now);
    const hour = Duration(hours: 1);
    for (final (start, end) in [
      (wedEnd.subtract(hour), wedEnd.add(hour)),
      (wed.subtract(hour), wed.add(hour)),
      (wed.add(const Duration(minutes: 30)), wed.add(hour)),
    ]) {
      expect(() => holds.add(start, end, reason, now: now), refuses('overlap'));
    }
    holds.add(wedEnd, wedEnd.add(hour), reason, now: now);
  });

  test('three in one ISO week, and more in the next', () {
    void hourOn(int day) => holds.add(
      DateTime(2026, 11, day, 9),
      DateTime(2026, 11, day, 10),
      reason,
      now: now,
    );
    [4, 5, 6].forEach(hourOn);
    expect(() => hourOn(7), refuses('3 holds'));
    hourOn(9); // Monday, ISO week 46
  });

  test('remove only before the start', () {
    final hold = holds.add(wed, wedEnd, reason, now: now);
    expect(() => holds.remove(hold.id, now: wed), refuses('already started'));
    holds.remove(hold.id, now: now);
    expect(holds.active(now: wed), isNull);
    expect(() => holds.remove(hold.id, now: now), refuses('unknown'));
  });

  test('remove uses the real clock by default', () {
    final start = real(const Duration(days: 1));
    final hold = holds.add(start, start.add(const Duration(hours: 1)), reason);
    holds.remove(hold.id);
    expect(holds.nextChange(), isNull);
  });

  test('ids are bounded, and never empty', () {
    final first = holds.add(wed, wedEnd, '!!! ${'word ' * 30}', now: now);
    expect(first.id.length, lessThanOrEqualTo(60));
    expect(first.id, startsWith('20261104T1700-word-word'));
    final symbols = holds.add(
      DateTime(2026, 11, 5),
      DateTime(2026, 11, 5, 1),
      '!!!!!!!!!!!!',
      now: now,
    );
    expect(symbols.id, '20261105T0000-hold');
  });

  test('a taken id gets a number', () {
    Hold taken(String id) =>
        Hold(id: id, start: wed, end: wedEnd, reason: reason, created: now);
    expect(
      makeId(
        [taken('20261104T1700-x'), taken('20261104T1700-x-2')],
        toWall(wed),
        'x',
      ),
      '20261104T1700-x-3',
    );
  });

  test('the default path is under HOME, and HOLDS_DATA wins', () {
    Holds(environment: {'HOME': tmp.path}).add(wed, wedEnd, reason, now: now);
    expect(
      File('${tmp.path}/.local/share/holds/holds.json').existsSync(),
      isTrue,
    );
    Holds(
      environment: {'HOME': '/nowhere', 'HOLDS_DATA': file.path},
    ).add(wed, wedEnd, reason, now: now);
    expect(file.existsSync(), isTrue);
  });

  test('no HOME fails closed', () {
    final lost = Holds(environment: {}, log: logged.add);
    expect(lost.active(now: wed), isNull);
    expect(logged.single, contains('HOME'));
  });

  group('a corrupt file fails closed and says so', () {
    final contents = [
      '{not json',
      '',
      '[]',
      '{"holds": {}}',
      '{"holds": [{"id": "x"}]}',
      jsonEncode({
        'holds': [row('nope', '2026-11-04T20:00')],
      }),
      // DateTime.parse would take this as 4 January 2027.
      jsonEncode({
        'holds': [row('2026-13-04T17:00', '2027-02-04T20:00')],
      }),
      '{"holds": [1]}',
      '\uFEFF{"holds": []}',
    ];
    for (final (index, content) in contents.indexed) {
      test('case $index', () {
        seed(content);
        expect(holds.active(now: wed), isNull);
        expect(holds.covers('g', now: wed), isFalse);
        expect(holds.nextChange(now: wed), isNull);
        expect(logged, hasLength(3));
        expect(
          () => holds.add(wed, wedEnd, reason, now: now),
          refuses('unreadable'),
        );
        expect(file.readAsBytesSync(), utf8.encode(content));
      });
    }

    test('bytes that are not UTF-8', () {
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync([0xff, 0xfe, 0x00]);
      expect(holds.active(now: wed), isNull);
      expect(logged, hasLength(1));
    });
  });

  test('a folder in place of the file fails closed', () {
    Directory(file.path).createSync(recursive: true);
    expect(holds.active(now: wed), isNull);
    expect(logged, hasLength(1));
  });

  test('a missing file is empty, with nothing logged', () {
    expect(holds.active(now: wed), isNull);
    expect(logged, isEmpty);
  });

  test('hand edits that overlap: the earliest start wins', () {
    seed(
      jsonEncode({
        'holds': [
          row('2026-11-04T18:00', '2026-11-04T21:00', 'b'),
          row('2026-11-04T17:00', '2026-11-04T19:00'),
        ],
      }),
    );
    expect(holds.active(now: DateTime(2026, 11, 4, 18, 30))?.id, 'a');
  });
}
