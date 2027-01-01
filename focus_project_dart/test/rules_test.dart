@TestOn('linux')
library;

import 'dart:io';

import 'package:focus_project/focus_project.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  const monday = Day(2026, 11, 2);
  late Home home;
  late DateTime now;
  late FocusProjects projects;

  setUp(() {
    home = Home();
    now = DateTime(2026, 11, 2, 21);
    projects = home.projects(() => now);
  });

  Future<Project> make({List<String> sites = const []}) => projects.create(
    'meta',
    name: 'Meta',
    start: monday,
    end: monday + 6,
    replaces: ['leetcode', 'book'],
    dailyMinutes: 60,
    unlockMinutes: 30,
    sitePatterns: sites,
  );

  Future<Project> makeInterview() => projects.create(
    'talk',
    name: 'Talk',
    start: monday,
    end: monday + 8,
    replaces: ['leetcode'],
    dailyMinutes: 120,
    unlockMinutes: 30,
    kind: interviewKind,
    testAt: WallTime(monday + 8, 18),
  );

  /// A session that ends at [end], with a beat every 5 minutes.
  Future<void> work(DateTime end, int minutes) async {
    for (var left = minutes; left >= 0; left -= 5) {
      await projects.recordActivity(
        'timer',
        'checkin',
        at: end.subtract(Duration(minutes: left)),
      );
    }
  }

  test('a gate stands down only on the days of the project', () async {
    await make();
    expect(projects.standsDown('reading', monday), isTrue);
    expect(projects.standsDown('tutor', monday), isFalse);
    expect(projects.standsDown('leetcode', monday + 7), isFalse);
  });

  test('a broken registry keeps the gate on and says so', () async {
    await make();
    final registry = File('${home.data.path}/projects.json');
    for (final bytes in [
      '{'.codeUnits,
      [0xff, 0xfe],
      '{"projects":3}'.codeUnits,
    ]) {
      registry.writeAsBytesSync(bytes);
      expect(projects.standsDown('leetcode', monday), isFalse);
      expect(projects.list, throwsA(isA<RegistryException>()));
      expect(projects.owedLock(), isNull);
      expect(await projects.harvest(), isFalse);
    }
    expect(home.warnings, isNotEmpty);
  });

  test('overtime pays the next day, and a second harvest nothing', () async {
    await make();
    await work(now, 100);
    now = DateTime(2026, 11, 3, 9);
    expect(await projects.harvest(), isTrue);
    expect(
      home.ledger.map(
        (row) => (row['day'], (row['detail']! as Map)['minutes']),
      ),
      [('2026-11-02', 60), ('2026-11-03', 40)],
    );
    expect(await projects.harvest(), isTrue);
    expect(home.ledger, hasLength(2));
    final status = await projects.status(monday + 1);
    expect((status.minutes, status.countedMinutes), (40, 40));
  });

  test('without the key nothing is paid, and the harvest fails', () async {
    await make();
    await work(now, 30);
    home.keyFile.deleteSync();
    expect(await projects.harvest(), isFalse);
    expect(home.ledger, isEmpty);
  });

  test('a broken ledger is left as it is', () async {
    await make();
    await work(now, 30);
    final ledger = File('${home.data.path}/ledger.json')
      ..writeAsStringSync('{"entries": [');
    expect(await projects.harvest(), isFalse);
    expect(ledger.readAsStringSync(), '{"entries": [');
  });

  test('a tracker that is down stops no other source', () async {
    await make(sites: ['leetcode.com']);
    home.trackerEnv.writeAsStringSync('KT_URL=http://127.0.0.1:1\n');
    await work(now, 30);
    expect(await projects.minutesFor(monday), 30);
    expect(home.warnings.join(), contains('source browser'));
  });

  test('a target goes up today, and down only tomorrow', () async {
    await make();
    final up = await projects.update('meta', dailyMinutes: 90);
    expect((up.effectiveFrom, up.project.dailyOn(monday)), (monday, 90));
    final down = await projects.update('meta', dailyMinutes: 60);
    expect(down.effectiveFrom, monday + 1);
    expect(down.project.dailyOn(monday), 90);
  });

  test('rules that are not shown lock the PC until the file comes', () async {
    await makeInterview();
    expect(projects.owedLock(), isNull);
    now = DateTime(2026, 11, 3, 8);
    expect(projects.owedLock()?.id, 'rules');
    final file = File('${home.folder.path}/rules.png')..writeAsStringSync('x');
    projects.recordEvidence('talk', 'rules', 'file', file: file);
    expect(projects.owedLock(), isNull);
  });

  test(
    'the phone check of the caller is asked; an error is no answer',
    () async {
      await makeInterview();
      await projects.addTrip('talk', monday + 2, monday + 3);
      now = DateTime(2026, 11, 3, 10);
      final id = 'phone:${monday + 2}';
      final ready = home.projects(() => now, phoneCheck: (_, _) => true);
      expect(ready.runChecks('talk'), {id: true});
      final broken = home.projects(
        () => now,
        phoneCheck: (_, _) => throw StateError('no phone'),
      );
      expect(broken.runChecks('talk'), {id: null});
      projects.recordEvidence('talk', id, 'tap');
      expect(ready.runChecks('talk'), isEmpty, reason: 'it is done');
    },
  );

  group('the work of a project', () {
    test('is its URL, or the first whole site', () async {
      expect(
        workUrlOf(await make(sites: ['*.', 'a*b', '*.x.io'])),
        'https://x.io',
      );
      final edited = await projects.update('meta', workUrl: 'http://a/b');
      expect(workUrlOf(edited.project), 'http://a/b');
    });

    test('opens by the script of the tutor', () async {
      final said = File('${home.folder.path}/said');
      final run = File('${home.folder.path}/run.sh')
        ..writeAsStringSync('#!/bin/sh\necho "\$@" >> "${said.path}"\n');
      expect(
        await projects.openWork(tutor: run.path, withSite: false),
        isFalse,
      );
      Process.runSync('chmod', ['+x', run.path]);
      expect(await projects.openWork(tutor: run.path, withSite: false), isTrue);
      await make();
      expect(await projects.openWork(tutor: run.path), isTrue);
      expect(said.readAsLinesSync(), [
        '--route /focus',
        '--route /focus?start=1',
      ]);
      expect(await projects.openWork(tutor: '${run.path}x'), isFalse);
    });
  });
}
