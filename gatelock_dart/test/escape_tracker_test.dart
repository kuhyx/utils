@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'twin.dart';

const _policy = EscapePolicy(name: 'sick', label: 'Sick day');
const _today = Day(2026, 12, 24);

const EscapeDraft _good = (
  reason: 'flu',
  onset: 'now',
  severity: 7,
  description: 'x',
);

void main() {
  late Directory dir;
  late List<String> log;
  setUp(() => (dir, log) = (tempFolder(), []));

  EscapeTracker tracker(String path, [EscapePolicy policy = _policy]) =>
      EscapeTracker(
        policy,
        path,
        integrity: LogIntegrity(keyFile: File('${dir.path}/key'), warn: ignore),
        warn: log.add,
      );

  test('budgets, waits and the written history are as in Python', () async {
    final twin = await Twin.start();
    final random = Random(120);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    final key = File('${dir.path}/key');
    var accepted = 0;
    for (var i = 0; i < 400; i++) {
      if (i.isEven) key.writeAsStringSync('secret');
      if (i % 9 == 0 && key.existsSync()) key.deleteSync();
      final integrity = LogIntegrity(keyFile: key, warn: ignore);
      final entries = [
        for (var n = random.nextInt(13); n > 0; n--)
          pick<Object?>([
            <String, Object?>{
              'date': '${_today - random.nextInt(100)}',
              'severity': pick<Object?>([3, 2.5, null, 'x']),
              'reason': pick(['flu', 'ząb', '']),
              if (random.nextBool())
                'description': pick(['ż😀' * 90, 'short', 'a\nb']),
            },
            <String, Object?>{},
            'no map',
          ]),
      ];
      for (final entry in entries.whereType<Map<String, Object?>>()) {
        if (random.nextInt(4) == 0) continue;
        if (integrity.sign(entry) case final hmac?) entry['hmac'] = hmac;
      }
      final text = pick([
        ...List.filled(
          9,
          jsonEncode({
            'used_days': [
              for (var n = random.nextInt(5); n > 0; n--)
                pick<Object?>([
                  '${_today - random.nextInt(100)}',
                  '${_today - pick([0, 6, 7, 29, 30, 89, 90])}',
                  '${_today + 1}',
                  '2026-12-3',
                  '2026-12- 3',
                  '2026-13-01',
                  '2026-2-31',
                  ' 2026-12-20',
                  '',
                  5,
                ]),
            ],
            'justifications': entries,
          }),
        ),
        '{}',
        '[]',
        '{"used_days":',
        '',
      ]);
      final paths = [
        for (final side in ['dart', 'python']) '${dir.path}/$i.$side',
      ];
      if (random.nextInt(12) > 0) {
        for (final path in paths) {
          File(path).writeAsStringSync(text);
        }
      }
      final policy = EscapePolicy(
        name: 'sick',
        label: pick(['Sick day', 'Urlop źle']),
        perWeek: random.nextInt(3) + 1,
        perMonth: random.nextInt(4) + 1,
        perQuarter: random.nextInt(9) + 1,
        lockoutSeconds: pick([0, 60, 120]),
        multiplier: pick([1, 2, 3]),
        minChars: pick([0, 5, 120]),
        reviewCount: pick([1, 3, 10]),
      );
      final draft = (
        reason: pick(['flu', ' flu\u00a0', 'źle "a"', '  ']),
        onset: pick(['now', '\tnow ', 'now', '']),
        severity: pick([0, 1, 5, 10, 11, 5, 5]),
        description: pick(['', ' four ', '😀' * 5, 'ż' * 120, 'a\nb' * 50]),
      );
      final mine = tracker(paths.first, policy);
      List<Object?> budget() => [
        mine.exhausted(today: _today),
        mine.waitSeconds(today: _today),
        mine.budgetSummary(today: _today),
        mine.formatRecent(),
      ];
      final before = budget();
      final wrong = mine.complaint(draft);
      if (wrong == null) {
        accepted++;
        expect(mine.record(draft, today: _today), isTrue);
      }
      final file = File(paths.first);
      expect(
        [
          mine.tampered,
          before,
          wrong,
          budget(),
          if (file.existsSync()) file.readAsStringSync() else null,
        ],
        await twin.call('escape', {
          'path': paths.last,
          'key': key.path,
          'today': '$_today',
          'policy': {
            'name': policy.name,
            'label': policy.label,
            'budget_per_7_days': policy.perWeek,
            'budget_per_30_days': policy.perMonth,
            'budget_per_90_days': policy.perQuarter,
            'lockout_seconds': policy.lockoutSeconds,
            'lockout_multiplier_per_recent': policy.multiplier,
            'justification_min_chars': policy.minChars,
            'history_review_count': policy.reviewCount,
          },
          'draft': {
            'reason': draft.reason,
            'onset': draft.onset,
            'severity': draft.severity,
            'description': draft.description,
          },
        }),
        reason: 'case $i: $text',
      );
    }
    expect(accepted, greaterThan(50));
  });

  test('a file that is no text has no uses, and one in the way is said', () {
    final path = '${dir.path}/a.json';
    File(path).writeAsBytesSync([0xff, 0xfe]);
    expect(tracker(path).usedDays, isEmpty);
    expect(log.single, startsWith('could not read escape history'));
    final blocked = tracker('$path/b.json');
    expect(blocked.record(_good, today: _today), isFalse);
    expect(log.last, startsWith('could not save escape history'));
  });

  test('a file with very many uses never makes the wait short', () {
    final path = '${dir.path}/a.json';
    File(
      path,
    ).writeAsStringSync(jsonEncode({'used_days': List.filled(70, '$_today')}));
    expect(tracker(path).waitSeconds(today: _today), greaterThan(1 << 40));
  });

  test('a use counts for the day in UTC', () {
    expect(utcDay(DateTime.parse('2026-12-25T00:30:00+01:00')), _today);
  });
}
