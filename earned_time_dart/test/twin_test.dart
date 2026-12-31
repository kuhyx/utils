/// Asks the live Python twin the same questions, for as long as it exists.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

const List<int> key = [116, 119, 105, 110];

const FocusProject project = FocusProject(
  start: Day(2026, 11, 1),
  dailyMinutes: 120,
  replaces: {'book', 'leetcode'},
);

/// Around every dated rule and both clock changes.
final List<Day> days = {
  for (final (first, count) in const [
    (Day(2026, 9, 25), 2),
    (Day(2026, 10, 1), 1),
    (Day(2026, 10, 5), 6),
    (Day(2026, 10, 17), 2),
    (Day(2026, 10, 25), 1),
    (Day(2026, 11, 1), 1),
    (Day(2026, 11, 8), 1),
    (Day(2026, 11, 14), 14),
    (Day(2026, 12, 13), 4),
    (Day(2026, 12, 25), 1),
    (Day(2027, 1, 1), 2),
    (Day(2027, 3, 28), 1),
  ])
    for (var i = 0; i < count; i++) first + i,
}.toList();

typedef Ask = Map<String, Object?>;

EarnedTime libraryFor(Ask ask) => EarnedTime(
  focus: (day) =>
      ask['focus']! as bool && day >= project.start ? project : null,
  lock: (_) => switch (ask['lock']) {
    [final int asks, final int owed] => LockDay(asks, owed),
    _ => null,
  },
  leisurePath: ask['leisure']! as String,
  sevenPath: ask['seven']! as String,
  log: (_) {},
);

List<Object?> show(Resolution res) => [
  [res.base.gamingMinutes, res.base.shutdownMinutes],
  [
    for (final term in res.terms)
      [term.earner.name, term.answer, term.gamingMinutes, term.shutdownMinutes],
  ],
  res.gamingMinutes,
  res.shutdownMinutes,
  res.sick,
  res.sickLiftMinutes,
  res.gamingEnforced,
];

List<Object?> grid(Ask ask) {
  final library = libraryFor(ask);
  final day = Day.tryParse(ask['day']! as String)!;
  final registry = switch (ask['mode']) {
    'legacy' => earners,
    'tutor' => tutorEarners,
    _ => library.earnersFor(day),
  };
  var all = [<String, int?>{}];
  for (final item in registry) {
    final options = item.kind == EarnerKind.counted
        ? const [null, 1, 2, 60]
        : const [0, 1];
    all = [
      for (final answers in all)
        for (final units in options) {...answers, item.name: units},
    ];
  }
  return [
    for (final answers in all)
      for (final (sick, leisure) in const [
        (false, null),
        (true, null),
        (false, true),
      ])
        show(
          library.resolve(
            answers,
            day: day,
            among: registry,
            sick: sick,
            leisure: leisure,
          ),
        ),
  ];
}

List<Object?> verdict(Maturity v) => [
  v.name,
  v.level.text,
  v.reasons,
  v.creditDays,
  v.creditRows,
  v.firstCredit?.toString(),
  v.lastCredit?.toString(),
  v.confirmedOn?.toString(),
  v.penaltyFrom?.toString(),
  v.penaltyStart?.toString(),
  v.checked,
];

List<Object?> ofEarner(
  EarnedTime library,
  Earner item,
  File ledger,
  File keyFile,
  Day day,
  DateTime now,
) {
  final minutes = library.dailyMinutes(item, ledger, keyFile, day - 9, day);
  return [
    item.name,
    for (final off in [false, true]) ...[
      library.doneToday(item, ledger, keyFile, now: now, gateOff: off),
      library.creditUnits(item, ledger, keyFile, day, gateOff: off),
      library.firstCreditAt(item, ledger, keyFile, day, gateOff: off),
      switch (library.readProgress(item, ledger, keyFile, day, gateOff: off)) {
        null => null,
        (:final done, :final target) => [done, target],
      },
    ],
    minutes?.map((day, units) => MapEntry('$day', units)),
    verdict(library.maturity(item, ledger, keyFile, day)),
  ];
}

List<Object?> ledgers(Ask ask) {
  final library = libraryFor(ask);
  final home = Directory(ask['home']! as String);
  final keyFile = File(ask['key']! as String);
  final day = Day.tryParse(ask['day']! as String)!;
  final now = DateTime.fromMillisecondsSinceEpoch((ask['now']! as int) * 1000);
  File fileOf(Earner item) => File('${home.path}/${item.ledger}');
  final registered = library.earnersFor(day);
  final progress = library.progressMap(
    day,
    home,
    keyFile,
    gateOff: {...ask['off']! as List<String>},
  );
  final res = library.resolve(
    {
      for (final e in registered)
        e.name: library.creditUnits(e, fileOf(e), keyFile, day),
    },
    day: day,
    firstCredits: {
      for (final e in registered)
        e.name: library.maturity(e, fileOf(e), keyFile, day).firstCredit,
    },
    sick: ask['sick']! as bool,
    progress: progress,
  );
  String cli(List<String> flags) {
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = runCli(
      ['maturity', '--day', '$day', ...flags],
      library,
      home: home,
      keyFile: keyFile,
      out: out,
      err: err,
    );
    expect((code, '$err'), (0, ''));
    return '$out';
  }

  return [
    [
      for (final e in {...library.allEarners(), ...registered})
        ofEarner(library, e, fileOf(e), keyFile, day, now),
    ],
    progress.map((name, p) => MapEntry(name, [p.done, p.target])),
    show(res),
    [
      library.earlierBy(day),
      library.shutdownCeilingFor(day),
      '${library.leisureFrom()}',
    ],
    [
      cli([]),
      cli(['--json']),
    ],
  ];
}

/// Random ledgers: mostly good rows, some bad in every way a file can be.
class Forge {
  Forge(this.random, this.day);

  final Random random;
  final Day day;

  T pick<T>(List<T> from) => from[random.nextInt(from.length)];

  bool chance(double part) => random.nextDouble() < part;

  Day near() => chance(0.6) ? day : day + pick([-30, -20, -8, -3, -2, -1, 1]);

  /// No 'nan': there Python raises and this library gives no day.
  Object? stamp(Day on) {
    final at = on.start.millisecondsSinceEpoch ~/ 1000 + random.nextInt(90000);
    return pick<Object?>([
      for (var i = 0; i < 6; i++) '$at.${random.nextInt(1000)}',
      at,
      at + 0.25,
      ' $at ',
      if (chance(0.3)) ...['soon', null, true, <Object?>[], ''],
    ]);
  }

  String written(Day on) => pick([
    '${on}T0${random.nextInt(10)}:15:00+00:00',
    '${on}T22:59:59.5+02:00',
    '${on}T12:00:00',
    '$on',
    'yesterday',
  ]);

  Object? count() => pick<Object?>([
    for (var i = 0; i < 4; i++) 1 + random.nextInt(50),
    if (chance(0.3)) ...[0, -5, '15', true, 2.5, null, 100000],
  ]);

  String slug() => pick(['two-sum', 'lru-cache', 'word-ladder']);

  Map<String, Object?> detailFor(Earner item, Day on) => switch (item.name) {
    'workout' => {
      'source': pick(['phone', 'rest_day', 'manual']),
      'completed_at': stamp(on),
      'declared_at': stamp(on - random.nextInt(2)),
    },
    'leetcode' => {
      'source': pick(['leetcode', 'leetcode', 'leetcode', 'manual_grant']),
      'submitted_at': stamp(on - random.nextInt(3)),
      if (chance(0.9)) 'title_slug': slug(),
      if (chance(0.1)) 'manual_grant': '1',
    },
    'reading' => {
      'bonus': pick<Object?>(['1', '1', '1', '0', 1]),
      'ended_at': stamp(on),
      if (chance(0.3)) 'grant_of': pick<Object?>(['session:a', '', 4]),
    },
    'anki' || 'automation' => {
      'anki_day': pick<Object?>(['$on', '$on', '${on + 1}', null]),
    },
    'tutor' ||
    'focus' => {'ended_at': stamp(on), if (chance(0.8)) 'minutes': count()},
    'cs2' => {'ended_at': stamp(on), 'active_min': count(), 'minutes': '20'},
    _ => {
      'source': pick([reviewSource, reviewSource, 'other']),
      'finished_at': stamp(on),
      if (chance(0.9)) 'title_slug': slug(),
    },
  };

  Object? row(Earner item, int index) {
    if (chance(0.02)) return pick<Object?>([null, 7, 'row', <Object?>[]]);
    final on = near();
    final progress = item.progressSource != null && chance(0.3);
    String number(int most) => chance(0.93)
        ? '${random.nextInt(most)}'
        : pick(['', '-1', '07', '1.5', '٣', '9999999999']);
    final row = <String, Object?>{
      'kind': progress
          ? 'progress'
          : pick(['credit', 'credit', 'credit', 'charge', 'note']),
      if (chance(0.97))
        'entry_id': pick<Object?>([
          for (var i = 0; i < 6; i++) '${item.name}:$index',
          'same',
          if (chance(0.3)) ...['manual:$index', null, index, 'żółw', 1.5],
        ]),
      if (chance(0.95)) 'day': chance(0.95) ? '$on' : pick(['', '2026-W43-2']),
      if (chance(0.8))
        'amount': chance(0.8) ? 1 : pick<Object?>([0, 0, -1, true, '1', 0.5]),
      if (chance(0.8)) 'created_at': written(on),
      'detail': progress
          ? {
              'source': chance(0.9) ? item.progressSource : 'other',
              'for_day': '$on',
              'done': number(5),
              'target': number(6),
            }
          : chance(0.97)
          ? detailFor(item, on)
          : pick<Object?>([null, 'text', <Object?>[]]),
    };
    row['hmac'] = rowSignature(row, key);
    if (chance(0.05)) row['hmac'] = pick<Object?>([null, 'f00', 3]);
    if (chance(0.03)) row['amount'] = 99;
    return row;
  }

  void write(File file, Earner item) {
    if (chance(0.03)) return;
    file.parent.createSync(recursive: true);
    if (chance(0.04)) {
      file.writeAsStringSync(pick(['', '{', '[]', '{"entries": {}}', 'null']));
      return;
    }
    final rows = [for (var i = 0; i < random.nextInt(40); i++) row(item, i)];
    file.writeAsStringSync(pythonJsonEncode({'version': 1, 'entries': rows}));
  }
}

void main() {
  final twin = Directory('../earned_time/earned_time');
  final skip = twin.existsSync() ? false : 'the Python twin is gone';
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('earned_twin'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> compare(
    List<Ask> asks,
    List<Object?> Function(Ask) mine, {
    void Function(List<Object?>)? look,
  }) async {
    final process = await Process.start(
      'python3',
      ['test/twin_driver.py'],
      environment: {'PYTHONPATH': twin.parent.absolute.path},
    );
    final errors = process.stderr.transform(utf8.decoder).join();
    final answers = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .toList();
    asks.map(jsonEncode).forEach(process.stdin.writeln);
    await process.stdin.close();
    final lines = await answers;
    expect(await process.exitCode, 0, reason: await errors);
    expect(lines, hasLength(asks.length));
    for (final (index, ask) in asks.indexed) {
      final answer = mine(ask);
      // The text first: a deep matcher is slow on a grid of this size.
      if (jsonEncode(answer) != jsonEncode(jsonDecode(lines[index]))) {
        expect(answer, jsonDecode(lines[index]), reason: '$ask');
      }
      look?.call(answer);
    }
  }

  Ask askOf(Day day, {required bool focus, String? home}) => {
    'day': '$day',
    'focus': focus,
    'leisure': '${home ?? tmp.path}/leisure_from',
    'seven': '${home ?? tmp.path}/seven_from',
    'lock': null,
  };

  test(
    'every answer of every day resolves the same',
    () async {
      await compare([
        for (final day in days)
          for (final (mode, focus) in const [
            ('legacy', false),
            ('tutor', false),
            ('default', false),
            ('default', true),
          ])
            {...askOf(day, focus: focus), 'mode': mode},
      ], grid);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'random ledgers read the same',
    () async {
      final asks = <Ask>[];
      for (var i = 0; i < 400; i++) {
        final random = Random(i);
        final day = days[random.nextInt(days.length)];
        final forge = Forge(random, day);
        final home = Directory('${tmp.path}/$i')..createSync();
        final keyFile = File('${home.path}/hmac.key');
        if (!forge.chance(0.03)) {
          keyFile.writeAsStringSync(forge.chance(0.03) ? ' \n' : 'twin\n');
        }
        final library = EarnedTime(focus: null, log: (_) {});
        for (final item in library.allEarners()) {
          forge.write(File('${home.path}/${item.ledger}'), item);
        }
        for (final name in ['leisure_from', 'seven_from']) {
          if (forge.chance(0.5)) continue;
          final text = forge.pick(['${day + 1}\n', '$day\n', '$day', 'soon\n']);
          File('${home.path}/$name').writeAsStringSync(text);
        }
        asks.add({
          ...askOf(day, focus: forge.chance(0.3), home: home.path),
          'home': home.path,
          'key': keyFile.path,
          'now':
              day.start.millisecondsSinceEpoch ~/ 1000 +
              3 * 3600 +
              random.nextInt(20 * 3600),
          'lock': forge.pick<Object?>([
            null,
            [0, 0],
            [30, 0],
            [60, 20],
            [45, 90],
          ]),
          'sick': forge.chance(0.3),
          'off': [
            for (final name in ['workout', 'leetcode', 'reading'])
              if (forge.chance(0.2)) name,
          ],
        });
      }
      final paid = <Object?>{};
      final shared = <Object?>{};
      final levels = <Object?>{};
      await compare(
        asks,
        ledgers,
        look: (answer) {
          for (final row in answer.first! as List<Object?>) {
            final [name, _, units, ...] = row! as List<Object?>;
            if (units is int && units > 0) paid.add(name);
            levels.add(((row as List<Object?>).last! as List<Object?>)[1]);
          }
          shared.addAll((answer[1]! as Map<String, Object?>).keys);
        },
      );
      // The ledgers must reach the paying branches, or equality proves little.
      expect(paid, {
        'workout', 'leetcode', 'reading', 'anki', 'automation', //
        'tutor', 'cs2', 'review', 'focus',
      });
      expect(shared, {'workout', 'leetcode', 'reading', 'review'});
      expect(levels, containsAll(['new', 'maturing']));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
