@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'twin.dart';

class _Bad {
  @override
  String toString() => throw StateError('no text');
}

void main() {
  late Directory folder;
  late DateTime wall;
  late Duration mono;
  late List<String> warnings;

  ErrorReporter make({
    String? version = '0.3.0',
    Duration stillAfter = const Duration(seconds: 5),
  }) => ErrorReporter(
    app: 'leetcode-guard',
    repo: 'kuhyx/leetcode-guard',
    spool: '${folder.path}/spool',
    build: 5,
    version: version,
    stillAfter: stillAfter,
    clock: () => wall,
    monotonic: () => mono,
    warn: warnings.add,
  );

  setUp(() {
    folder = tempFolder();
    wall = DateTime.utc(2027, 1, 15, 8, 0, 0, 1, 999);
    mono = Duration.zero;
    warnings = [];
  });

  File spoolFile() => File('${folder.path}/spool/leetcode-guard.jsonl');
  List<Map<String, Object?>> lines() => [
    if (spoolFile().existsSync())
      for (final line in spoolFile().readAsLinesSync())
        jsonDecode(line) as Map<String, Object?>,
  ];

  test('Python writes the same bytes', () async {
    final twin = await Twin.start();
    for (final version in [null, '', '0.3.0']) {
      make(version: version)
        ..report('uncaught', 'źle "12"\n\u{1f600}')
        ..slow('coach.load', 2000, waitId: 'a-1', route: 'coach')
        ..slow('x', 1500, waitId: 'a-2', route: '', still: true)
        ..slow('y', 9, waitId: 'b', cause: {'pcStalledMs': 7, 'route': 'z'});
      await twin.call('spool', {
        'path': '${folder.path}/python',
        'now': wall.microsecondsSinceEpoch / 1e6,
        'version': version,
      });
    }
    expect(
      spoolFile().readAsStringSync(),
      File('${folder.path}/python/leetcode-guard.jsonl').readAsStringSync(),
    );
    expect(lines(), hasLength(12));
    expect(warnings, isEmpty);
  });

  test('an error has its type and the frames without a home folder', () {
    final reporter = make();
    try {
      throw const FormatException('bad 12');
    } on FormatException catch (error, stack) {
      reporter.report('uncaught.dart', error, stack);
    }
    final entry = lines().single;
    expect(entry['error'], 'FormatException: bad 12');
    expect(entry['mark'], 'leetcode_guard/');
    final stack = entry['stack']! as List;
    expect(stack.first, startsWith('error_spool_test.dart:'));
    expect(stack.join(), isNot(contains('/home/')));
  });

  test('the same error counts once in its window', () {
    final reporter = make();
    for (var i = 0; i < 5; i++) {
      reporter.report('k', 'same');
    }
    expect(lines(), hasLength(1));
    wall = wall.add(ErrorReporter.window);
    reporter.report('k', 'same');
    expect(lines(), hasLength(2));
  });

  test('each minute has a cap', () {
    final reporter = make();
    for (var i = 0; i < 40; i++) {
      reporter
        ..report('k', 'e$i')
        ..slow('op', 2000, waitId: '$i');
    }
    expect(lines(), hasLength(20 + 30));
    wall = wall.add(const Duration(minutes: 1));
    reporter.report('k', 'later');
    expect(lines(), hasLength(51));
  });

  test('a report that fails is only logged', () {
    make().report('k', _Bad());
    expect(warnings, hasLength(1));
    spoolFile().parent.createSync(recursive: true);
    Directory(spoolFile().path).createSync();
    make()
      ..report('k', 'other')
      ..slow('op', 2000, waitId: 'w');
    expect(warnings, hasLength(3));
  });

  test('a long wait is written once, by the time that no clock step moves', () {
    final reporter = make();
    final quick = reporter.begin('quick');
    wall = wall.add(const Duration(seconds: 90));
    mono += const Duration(seconds: 1);
    quick.end();
    expect(lines(), isEmpty);
    final wait = reporter.begin('coach.load', route: 'coach');
    mono += const Duration(milliseconds: 1200);
    wait
      ..end()
      ..end();
    expect(lines().single, containsPair('durationMs', 1200));
    expect(lines().single, containsPair('still', false));
    expect(wait.id, endsWith('-2'));
  });

  test('a wait that goes on is written, and then its end', () async {
    final reporter = make(stillAfter: const Duration(milliseconds: 10));
    final wait = reporter.begin('hung');
    mono += const Duration(milliseconds: 6);
    while (lines().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    wait.end();
    final [still, end] = lines();
    expect([still['still'], end['still']], [true, false]);
    expect(still['waitId'], end['waitId']);
  });

  test('wait() times work that fails too', () async {
    await expectLater(
      make().wait<void>('op', () {
        mono += const Duration(seconds: 2);
        throw const FormatException();
      }),
      throwsFormatException,
    );
    expect(lines().single['operation'], 'op');
  });

  test('two programs write at once and no line is lost', () async {
    final twin = await Twin.start();
    final path = '${folder.path}/spool';
    final other = twin.call('spam', {'path': path, 'count': 400});
    for (var i = 0; i < 400; i++) {
      ErrorReporter(
        app: 'leetcode-guard',
        repo: 'r',
        spool: path,
      ).report('dart', 'e$i');
      if (i % 20 == 0) await Future<void>.delayed(Duration.zero);
    }
    await other;
    expect(lines().where((line) => line['kind'] == 'dart'), hasLength(400));
    expect(lines(), hasLength(800));
  });

  test('the folder follows the XDG rule, and paths lose their home', () {
    expect(
      defaultSpool({'XDG_STATE_HOME': '/s', 'HOME': '/h'}),
      '/s/app-errors-spool',
    );
    expect(
      defaultSpool({'XDG_STATE_HOME': '', 'HOME': '/h'}),
      '/h/.local/state/app-errors-spool',
    );
    final reporter = make();
    expect(
      reporter.shortPath('/x/lib/python3.15/site-packages/gatelock/a.py'),
      'gatelock/a.py',
    );
    expect(
      reporter.shortPath('/home/u/src/leetcode-guard/leetcode_guard/ui.dart'),
      'leetcode_guard/ui.dart',
    );
    expect(reporter.shortPath('/somewhere/else.dart'), 'else.dart');
  });

  test('the mode fills the parts of the policy that are left out', () {
    const hard = GrabPolicy();
    expect(
      [hard.kind, hard.disableVt, hard.unmanaged],
      [GrabKind.global, true, true],
    );
    const soft = GrabPolicy(mode: LockMode.soft);
    expect(
      [soft.kind, soft.disableVt, soft.unmanaged],
      [GrabKind.none, false, false],
    );
    const own = GrabPolicy(kind: GrabKind.local, disableVt: false);
    expect(
      [own.kind, own.disableVt, own.unmanaged],
      [GrabKind.local, false, true],
    );
  });
}
