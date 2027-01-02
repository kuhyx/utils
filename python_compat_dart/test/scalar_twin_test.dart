/// Compares days, floats and ISO times with live Python.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

const String driver = '''
import json, sys
from datetime import UTC, date, datetime
def attempt(f, *a):
    try:
        return f(*a)
    except (ValueError, OverflowError):
        return None
for line in sys.stdin:
    kind, raw = json.loads(line)
    if kind == "float":
        v = attempt(float, str(raw))
        print(json.dumps(None if v is None else repr(v)))
    elif kind == "date":
        print(json.dumps(attempt(lambda: date.fromisoformat(raw).isoformat())))
    elif kind == "instant":
        v = attempt(lambda: datetime.fromisoformat(str(raw)).timestamp())
        print(json.dumps(None if v is None else repr(v)))
    elif kind == "repr":
        print(json.dumps(repr(raw)))
    elif kind == "str":
        print(json.dumps(str(raw)))
    else:
        print(json.dumps(attempt(lambda: datetime.fromtimestamp(raw, tz=UTC)
            .astimezone().date().isoformat())))
''';

Object? runDart(String kind, Object? raw) => switch (kind) {
  'float' => switch (pythonFloatOf(raw)) {
    null => null,
    final value => pythonStrOf(value),
  },
  'date' => Day.tryParse(raw! as String)?.toString(),
  'instant' => switch (pythonInstantOf(raw)) {
    null => null,
    final value => pythonFloat(secondsOf(value)),
  },
  'repr' => pythonReprOf(raw! as String),
  'str' => pythonStrOf(raw),
  _ => dayOfSeconds(raw! as double)?.toString(),
};

const List<Object?> floats = [
  null, true, false, 0, -7, 1.5, 1e22, '', ' ', '1', ' 1 ', '\t1\n', '1 2',
  '1_000', '1__0', '_1', '1_', '1_.5', '1._5', '1.', '.5', '.', '-.5', '+1',
  '--1', '1e5', '1E+5', '1e', 'e5', '1e1_0', '1e400', '-1e400', 'nan', '-NaN',
  'inf', '-Infinity', '+INF', 'infin', '0x10', '1,5', '1\u00a0', '\ufeff1', //
];
const List<String> dates = [
  '2026-10-20', '20261020', '2026-W43', '2026W43', '2026-W43-2', '2026W432',
  '2026-1020', '202610-20', '2026-02-29', '2028-02-29', '0000-01-01',
  '0001-01-01', '9999-12-31', '2026-13-01', '2026-W53', '2027-W53', '2026-W00',
  '2026-W54', '2026-W43-0', '2026-W43-8', '0001-W01-1', '9999-W52-7', '2026',
  '2026-10-20\n', ' 2026-10-20', '+026-10-20', '', 'None', '2025-W01-1', //
];
const List<String> zones = [
  '', 'Z', '+00:00', '+01:00', '-0530', '+23:59:59.999999', '+24:00', '+01',
  '+1', '-00:00:01', '+01:60', '+01:00:60', 'Z ', '+0100:00', '+01:00:00.5',
  'z', '+', '-01:0000', //
];
const List<String> times = [
  '', '12', '12:30', '1230', '12:30:15', '123015', '12:3015', '1230:15',
  '12:30:15.5', '12:30:15,123456', '12:30:15.1234567', '123015.25', '12:30.5',
  '24:00', '24', '2400', '24:00:01', '25:00', '12:60', '12:30:60', '12:', '1',
  '12:30:', '12:30:15.', '24:00:00.000000', '24:00:00.1', '12:30:15.x', //
];

void main() {
  test('Python reads days, floats and ISO times the same way', () async {
    final random = Random(656);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    String two(int below) => '${random.nextInt(below)}'.padLeft(2, '0');
    String mutate(String text) {
      if (text.isEmpty) return text;
      final at = random.nextInt(text.length);
      final put = pick(['', '0', '9', '-', ':', 'W', 'T', '+', '.', ' ']);
      return text.replaceRange(at, at + 1, put);
    }

    final cases = <(String, Object?)>[
      for (final raw in floats) ('float', raw),
      for (final raw in dates) ('date', raw),
      // Every character up to Cyrillic, then one of each odd kind.
      for (var code = 0; code < 0x378; code++)
        ('repr', 'a${String.fromCharCode(code)}'),
      for (final raw in [
        '',
        "it's",
        'a "b"',
        '''it's "b"''',
        r'\n',
        '\u2028',
        '\u3000',
        '\u200b',
        '🙂', '\ufeff', '\ue000', '\u{e0001}', 'zażółć', //
      ])
        ('repr', raw),
      for (final raw in const <Object>[
        <Object>[], <String, Object>{}, [null, true, 1e22, 'ó', "it's"], //
        {
          'x': 1,
          'y': ['a', 2.0],
          "it's": <String, Object>{},
        },
      ])
        ('str', raw),
      for (final day in ['2026-10-20', '20261020', '2026-W43-2', '2026W432'])
        for (final mark in ['T', ' ', '-', '🙂', 'ż'])
          for (final time in times)
            for (final zone in zones) ('instant', '$day$mark$time$zone'),
      for (final day in dates)
        for (final time in ['', 'T', 'T24:00', 'T12', '12', '1230'])
          if (!day.startsWith('0') && !day.startsWith('9'))
            ('instant', '$day$time'),
      ('instant', null),
      ('instant', 20261020),
      for (var i = 0; i < 3000; i++)
        (
          'instant',
          mutate(
            '2026-${two(13)}-${two(32)}T${two(25)}:${two(61)}:${two(61)}'
            '${pick(zones)}',
          ),
        ),
      // Every quarter of an hour around both clock changes.
      for (final day in ['2026-03-29', '2026-10-25'])
        for (var hour = 0; hour < 5; hour++)
          for (final minute in ['00', '15', '30', '45'])
            ('instant', '${day}T0$hour:$minute'),
      for (var i = 0; i < 2000; i++) ('date', mutate(pick(dates))),
      for (var i = 0; i < 3000; i++)
        ('day', random.nextDouble() * 4e9 - (i.isEven ? 0 : 2e9)),
      for (var day = 0; day < 800; day++)
        for (final shift in [-1e-6, -4e-7, 5e-7, 1e-6])
          ('day', secondsOf((const Day(2026, 1, 1) + day).start) + shift),
    ];
    final process = await Process.start('python3', ['-c', driver]);
    final errors = process.stderr.transform(utf8.decoder).join();
    final answers = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .map(jsonDecode)
        .toList();
    for (final (kind, raw) in cases) {
      process.stdin.writeln(jsonEncode([kind, raw]));
    }
    await process.stdin.close();
    final python = await answers;
    expect(await process.exitCode, 0, reason: await errors);
    expect(python, hasLength(cases.length));
    final wrong = [
      for (final (index, (kind, raw)) in cases.indexed)
        if (runDart(kind, raw) != python[index] &&
            !(kind == 'instant' && '$raw'.startsWith('0')))
          '$kind ${jsonEncode(raw)}: ${runDart(kind, raw)} / ${python[index]}',
    ];
    expect(wrong.take(20), isEmpty, reason: '${wrong.length} differ');
  });

  test('strip takes off what the regex class of a space has', () {
    final space = RegExp('^[$pythonSpaceClass]\$');
    for (var unit = 0; unit <= 0xffff; unit++) {
      final char = String.fromCharCode(unit);
      final kept = space.hasMatch(char) ? '' : char;
      expect(pythonStrip(char), kept, reason: '$unit');
    }
    expect(pythonStrip(' \n a\u3000b \x1f'), 'a\u3000b');
    expect(pythonStrip(''), '');
  });

  test('days count, compare and end as dates do', () {
    const day = Day(2026, 12, 31);
    expect(day + 1, const Day(2027, 1, 1));
    expect(const Day(2027, 1, 1) - 1, day);
    expect(const Day(2027, 1, 1).since(day), 1);
    expect(day.weekday, DateTime.thursday);
    expect(day < Day.max && day <= day && day >= day && Day.max > day, isTrue);
    expect([Day.max, day]..sort(), [day, Day.max]);
    expect({day, Day.of(day.start), Day.of(day.end)}, hasLength(1));
    expect(() => Day.max + 1, throwsRangeError);
    expect(() => Day.parse('2026'), throwsFormatException);
    expect(dayOfSeconds(double.nan), isNull);
    expect(dayOfSeconds(double.infinity), isNull);
    expect(dayOfSeconds(1000000000000000000), isNull);
  });
}
