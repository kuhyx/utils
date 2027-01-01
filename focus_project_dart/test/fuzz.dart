/// Random calls and files for the twins.
library;

import 'dart:convert';
import 'dart:math';

import 'package:focus_project/focus_project.dart';
import 'package:python_compat/python_compat.dart';

import 'support.dart';

const _ids = ['meta-2026', 'a', 'sql', 'trip1'];
const _sites = [
  'leetcode.com',
  '*.LeetCode.com',
  'www.neetcode.io',
  'sql',
  'x.io',
  '',
];

/// Random calls and files, the same for a seed.
class Fuzz {
  Fuzz(int seed) : random = Random(seed);

  final Random random;
  DateTime now = DateTime(2026);

  Day get today => Day.of(now);

  T pick<T>(List<T> from) => from[random.nextInt(from.length)];

  bool chance(int percent) => random.nextInt(100) < percent;

  List<T> some<T>(List<T> from, int most) => [
    for (var i = random.nextInt(most + 1); i > 0; i--) pick(from),
  ];

  /// Days around the change to winter time, or the day the timer got stricter.
  void newClock() => now = DateTime(
    2026,
    pick([10, 11, 11, 11]),
    random.nextInt(30) + 1,
    random.nextInt(24),
    random.nextInt(60),
    random.nextInt(60),
    random.nextInt(1000),
  );

  Day near([int back = 6, int ahead = 12]) =>
      today + (random.nextInt(back + ahead + 1) - back);

  Day saturday(Day from) => from + (DateTime.saturday - from.weekday) % 7;

  /// The projects that were made.
  List<String> known = [];

  String id() =>
      chance(4) || known.isEmpty ? pick(['none', 'ż', "it's"]) : pick(known);

  List<String> gateNames() => chance(5)
      ? pick([
          <String>[],
          ['gym'],
        ])
      : [
          pick(gates),
          ...some([...gates, 'book'], 2),
        ];

  String url() => pick([
    '',
    '',
    'https://leetcode.com/studyplan/',
    'http://ż.pl/a?b=c#d',
    if (chance(20)) ...['ftp://a', 'https://', 'https://a b', 'x', 'https:a'],
  ]);

  Map<String, Object?> create() {
    final start = near(9, 5);
    final interview = chance(50);
    final end = start + (random.nextInt(25) - (chance(5) ? 9 : 0));
    final daily = pick([30, 60, 90, 120]);
    return {
      'id': chance(4) ? pick(['Ą', 'A b', '-x', '']) : pick(_ids),
      'fields': {
        'name': pick(['Meta', 'zażółć', if (chance(10)) '  ']),
        'start': '$start',
        'end': '$end',
        'replaces': gateNames(),
        'daily_minutes': daily,
        'unlock_minutes': pick([0, 30, daily, if (chance(10)) 300]),
        if (chance(70)) 'subjects': some(['algo', 'ż'], 2),
        if (chance(85)) 'site_patterns': some(_sites, 3),
        'work_url': url(),
        if (interview || chance(4)) ...{
          'kind': chance(3) ? 'exam' : 'interview',
          if (!chance(3))
            'test_at':
                '${chance(4) ? near() : end}'
                'T${pick(['18:00:00', '09:30:00', '00:00:00'])}',
          'invite_url': url(),
          if (chance(30)) 'trips': [trip()],
          if (chance(30))
            'weekend_answers': {
              '${saturday(start) + 7 * random.nextInt(2)}': chance(50),
            },
        },
      },
    };
  }

  Map<String, Object?> trip() {
    final start = near(3, 15);
    return {
      'start': '$start',
      'end': '${start + (random.nextInt(4) - (chance(8) ? 2 : 0))}',
    };
  }

  Map<String, Object?> update() => {
    'id': id(),
    'today': '$today',
    'changes': {
      if (chance(15)) 'name': pick(['Nowa', '']),
      if (chance(10)) 'start': '${near()}',
      if (chance(25)) 'end': '${near(2, 20)}',
      if (chance(30)) 'replaces': gateNames(),
      if (chance(40)) 'daily_minutes': pick([30, 60, 90, 120, 20]),
      if (chance(30)) 'unlock_minutes': pick([0, 30, 60, 90]),
      if (chance(20)) 'subjects': some(['algo', 'ż'], 2),
      if (chance(20)) 'site_patterns': some(_sites, 2),
      if (chance(20)) 'work_url': url(),
    },
  };

  Map<String, Object?> evidence(String file) {
    final milestone = pick([
      'rules',
      'mock',
      'slot',
      'phone',
      'phone:${near(2, 14)}',
      'phone:${near(2, 14)}',
      'trip_ask:${near()}',
      'żart',
    ]);
    final kind = chance(8)
        ? pick(['check', 'tap', 'score', "o'k"])
        : switch (milestone.split(':').first) {
            'rules' => 'file',
            'mock' => 'score',
            'slot' => pick(['slot', 'slot_confirm']),
            'phone' when milestone == 'phone' => 'phone_check',
            _ => 'tap',
          };
    final ms = now.millisecondsSinceEpoch;
    return {
      'id': id(),
      'milestone': milestone,
      'kind': kind,
      'value': switch (kind) {
        'score' => pick<Object?>([3, 2.5, 0, -1, true, null, '3']),
        'slot' => pick<Object?>([
          '${near()}T1${random.nextInt(10)}:00',
          '${near()}T10:30:15.25',
          '${near()}',
          'soon',
          '2026-11-11T10:00+01:00',
          7,
        ]),
        'phone_check' => pick<Object?>([
          for (final late in [0, 3600000, 90000000])
            {
              'plan': chance(85),
              'due': random.nextInt(3),
              'seen_ms': ms - late,
            },
          {'plan': 1, 'due': 1, 'seen_ms': 1},
          {'plan': true, 'due': -1, 'seen_ms': 1},
          {'plan': true, 'due': 1},
          null,
        ]),
        'slot_confirm' => pick<Object?>([true, null, null, 1, false, 'x']),
        _ => null,
      },
      if (kind == 'file') 'file': chance(85) ? file : '$file.none',
    };
  }

  /// One call: its name and its arguments.
  (String, Map<String, Object?>) call(String file) => switch (random.nextInt(
    24,
  )) {
    0 || 1 || 2 => ('create', create()),
    3 => ('end', {'id': id(), 'day': '${near(2, 9)}'}),
    4 || 5 => ('update', update()),
    6 || 7 => ('trip', {'id': id(), ...trip()}),
    8 || 9 => (
      'weekend',
      {
        'id': id(),
        'day': '${chance(85) ? saturday(near(2, 14)) : near(2, 14)}',
        'trip': chance(50),
      },
    ),
    10 || 11 || 12 || 13 => ('evidence', evidence(file)),
    14 || 15 => ('checks', {'id': id()}),
    16 => ('milestones', {}),
    17 => ('owed', {}),
    18 => ('active', {'day': '${near()}'}),
    19 => (
      'down',
      {
        'gate': pick([...gates, 'book', 'gym']),
        'day': '${near()}',
      },
    ),
    20 => (
      'record',
      {
        'source': pick(['timer', 'tutor', 'sql_drills', if (chance(9)) 'x']),
        'kind': pick(['start', 'checkin', 'stop', if (chance(9)) "it's"]),
        if (chance(50))
          'ts':
              now.millisecondsSinceEpoch / 1000 +
              pick([-90000, -60, 0, 60, 120, 121, 500]),
        if (chance(20)) 'project': pick(_ids),
        'dev': chance(5) ? 'tv' : pick(['pc', 'phone']),
        if (chance(30)) 'meta': {'żółć': 1.5},
      },
    ),
    21 => (pick(['minutes', 'unbacked', 'balance']), {'day': '${near(9, 1)}'}),
    22 => ('status', {'day': '${chance(60) ? today : near(9, 2)}'}),
    _ => ('harvest', {}),
  };

  /// Sessions of work in the days around now, with lines that are broken.
  String activity() {
    final rows = <String>[];
    final start = now.millisecondsSinceEpoch / 1000 - 12 * 86400;
    for (var i = random.nextInt(25); i > 0; i--) {
      var ts = (start + random.nextInt(13 * 86400)).floorToDouble();
      final id = pick(_ids);
      for (var beat = random.nextInt(25); beat > 0; beat--) {
        rows.add(
          jsonEncode({
            'ts': chance(50) ? ts : ts.toInt(),
            'source': pick(['timer', 'timer', 'timer', 'tutor', 'sql_drills']),
            'kind': pick(['checkin', 'checkin', 'heartbeat', 'start', 'stop']),
            'project': chance(95) ? id : null,
          }),
        );
        if (!chance(8)) ts += pick([60, 300, 300, 300, 599, 600, 601, 1500]);
      }
      if (chance(10)) {
        rows.add(pick(['', '{', '[]', '{"project":"a","ts":"1"}', '7']));
      }
    }
    return rows.map((row) => '$row\n').join();
  }

  /// A ledger of leetcode-guard: signed rows, and some that are not genuine.
  String leetcode() => pythonJsonEncode({
    'entries': [
      for (var i = random.nextInt(12); i > 0; i--)
        if ({
              'kind': chance(90) ? 'credit' : 'debit',
              'entry_id': chance(90) ? 'ac:$i' : 'x:$i',
              'detail': {
                'submitted_at':
                    now.millisecondsSinceEpoch ~/ 1000 -
                    random.nextInt(9 * 86400),
              },
            }
            case final row)
          {
            ...row,
            'hmac': chance(90) ? rowSignature(row, utf8.encode(testKey)) : 'no',
          },
    ],
  });

  /// What the tracker of windows answers, by path.
  Map<String, Object?> tracker() {
    String stamp(double seconds) => DateTime.fromMillisecondsSinceEpoch(
      (seconds * 1000).round(),
      isUtc: true,
    ).toIso8601String();
    List<Object?> events(List<Map<String, Object?>> kinds) => [
      for (var i = random.nextInt(40); i > 0; i--)
        {
          'timestamp': stamp(
            now.millisecondsSinceEpoch / 1000 - random.nextInt(8 * 86400) + .5,
          ),
          'duration': pick<Object?>([60, 1800.25, 5000, 0]),
          'data': pick(kinds),
        },
    ];
    final buckets = {
      for (final (id, type, host) in [
        ('w-pc', 'currentwindow', 'pc'),
        ('a-pc', 'afkstatus', 'pc'),
        ('w-phone', 'currentwindow', 'phone'),
        ('odd', 'web.tab', 'pc'),
      ])
        if (chance(85)) id: {'id': id, 'type': type, 'hostname': host},
    };
    return {
      '/api/0/buckets': buckets,
      for (final id in buckets.keys)
        '/api/0/buckets/$id/events': events(
          id.startsWith('a')
              ? [
                  {'status': 'afk'},
                  {'status': 'not-afk'},
                  {'status': 'not-afk'},
                ]
              : [
                  {'app': 'Helium', 'title': 'Two Sum - LeetCode'},
                  {'app': 'mpv', 'title': 'leetcode'},
                  {'app': 'x', 'url': 'https://www.neetcode.io/a'},
                  {'app': 'term', 'title': 'SQL'},
                  {'app': null},
                ],
        ),
    };
  }
}
