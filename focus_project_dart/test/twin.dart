/// Runs the same calls with the live Python twin, for as long as it exists.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:focus_project/focus_project.dart';
import 'package:test/test.dart';

import 'fuzz.dart';
import 'support.dart';

/// The answer of Dart, in the words of the driver.
Future<Object?> answerOf(
  FocusProjects projects,
  String op,
  Map<String, Object?> args,
) async {
  Day day([String key = 'day']) => Day.parse(args[key]! as String);
  final id = args['id'] as String? ?? '';
  Future<Object?> run() async => switch (op) {
    'create' => (await createWith(
      projects,
      id,
      args['fields']! as Map<String, Object?>,
    )).toJson(),
    'end' => (await projects.end(id, day())).toJson(),
    'update' => await updateWith(
      projects,
      id,
      day('today'),
      args['changes']! as Map<String, Object?>,
    ),
    'trip' => (await projects.addTrip(id, day('start'), day('end'))).toJson(),
    'weekend' => (await projects.answerWeekend(
      id,
      day(),
      trip: args['trip']! as bool,
    )).toJson(),
    'evidence' => switch (projects.recordEvidence(
      id,
      args['milestone']! as String,
      args['kind']! as String,
      value: args['value'],
      file: switch (args['file']) {
        final String path => File(path),
        _ => null,
      },
    )) {
      final row => [row.ms, row.milestone, row.kind, row.value],
    },
    'checks' => projects.runChecks(id),
    'milestones' => [
      for (final project in projects.list())
        [for (final item in projects.milestones(project)) item.toJson()],
    ],
    'owed' => projects.owedLock()?.toJson(),
    'active' => projects.active(day())?.id,
    'down' => projects.standsDown(args['gate']! as String, day()),
    'status' => (await projects.status(day())).toJson(),
    'balance' => switch (await projects.balance(day())) {
      final found => [found.own, found.carriedIn, found.carryOut],
    },
    'minutes' => await projects.minutesFor(day()),
    'unbacked' => await projects.unbackedMinutesFor(day()),
    'record' =>
      await projects
          .recordActivity(
            args['source']! as String,
            args['kind']! as String,
            at: switch (args['ts']) {
              final num ts => DateTime.fromMillisecondsSinceEpoch(
                (ts * 1000).round(),
              ),
              _ => null,
            },
            project: args['project'] as String?,
            device: args['dev']! as String,
            meta: args['meta'] as Map<String, Object?>? ?? const {},
          )
          .then((_) => null),
    _ => await projects.harvest(),
  };
  try {
    return {'ok': await run()};
  } on UnknownProjectException catch (error) {
    return {'unknown': error.id};
  } on RegistryException {
    return {'registry': true};
  } on LedgerException {
    return {'ledger': true};
  } on FocusProjectException catch (error) {
    return {'refused': error.message};
  }
}

/// Into how many suites the rounds go.
const int _parts = 4;

/// The rounds of one [part]: `twin_<part>_test.dart` share them out, and run
/// side by side.
void twinTests(int part) {
  final seed = int.parse(Platform.environment['SEED'] ?? '656');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '60');

  test('each call answers and writes as Python does', () async {
    final twin = File('test/twin_driver.py').absolute;
    final root = twin.parent.parent.parent.path;
    final fuzz = Fuzz(seed * _parts + part);
    final dart = Home();
    final python = Home();
    final shared = Home();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var pages = <String, Object?>{};
    server.listen((request) async {
      final page = pages[request.uri.path];
      final response = request.response;
      if (page == null ||
          request.headers.value('authorization') != 'Bearer t') {
        response.statusCode = 500;
      } else {
        response.write(jsonEncode(page));
      }
      await response.close();
    });
    shared.trackerEnv.writeAsStringSync(
      '# x\nKT_URL="http://127.0.0.1:${server.port}/"\nKT_TOKEN=t\n',
    );
    final proof = File('${shared.folder.path}/zdjęcie (1).png')
      ..writeAsStringSync('png');

    final process = await Process.start(
      'python3',
      [twin.path],
      environment: {
        'PYTHONPATH': '$root/focus_project:$root/earned_time',
        'FOCUS_PROJECT_DATA': python.data.path,
        'FOCUS_PROJECT_KEY': shared.keyFile.path,
        'FOCUS_PROJECT_LEETCODE_LEDGER': shared.leetcode.path,
        'KUHYTRACK_ENV': shared.trackerEnv.path,
      },
    );
    final errors = process.stderr.transform(utf8.decoder).join();
    final answers = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    addTearDown(process.kill);
    final projects = FocusProjects(
      directory: dart.data,
      keyFile: shared.keyFile,
      leetcodeLedger: shared.leetcode,
      trackerEnv: shared.trackerEnv,
      clock: () => fuzz.now,
      log: dart.warnings.add,
    );

    final seen = <String, int>{};
    for (var round = 0; round < rounds / _parts; round++) {
      fuzz.newClock();
      pages = fuzz.chance(10) ? {} : fuzz.tracker();
      shared.leetcode.writeAsStringSync(
        fuzz.chance(5) ? 'broken' : fuzz.leetcode(),
      );
      final activity = fuzz.activity();
      for (final home in [dart, python]) {
        home.clear();
        fuzz.known.clear();
        if (activity.isNotEmpty) {
          File('${home.data.path}/activity.jsonl').writeAsStringSync(activity);
        }
      }
      for (var step = 0; step < 50; step++) {
        final (op, args) = step < 2
            ? ('create', fuzz.create())
            : fuzz.call(proof.path);
        process.stdin.writeln(
          jsonEncode({
            'op': op,
            'args': args,
            'now': fuzz.now.millisecondsSinceEpoch / 1000,
          }),
        );
        final got = jsonDecode(jsonEncode(await answerOf(projects, op, args)));
        if (!await answers.moveNext()) fail(await errors);
        final reason =
            'seed $seed part $part round $round step $step at ${fuzz.now}: $op '
            '${jsonEncode(args)}\n${dart.warnings.reversed.take(3)}';
        final want = jsonDecode(answers.current) as Map<String, Object?>;
        expect(got, want, reason: reason);
        expect(dart.files(), python.files(), reason: reason);
        if (op == 'create' && want.containsKey('ok')) {
          fuzz.known.add(args['id']! as String);
        }
        seen.update('$op ${want.keys.first}', (n) => n + 1, ifAbsent: () => 1);
        if (fuzz.chance(60)) {
          fuzz.now = fuzz.now.add(
            Duration(minutes: fuzz.random.nextInt(fuzz.chance(20) ? 3000 : 90)),
          );
        }
      }
    }
    await process.stdin.close();
    expect(await process.exitCode, 0, reason: await errors);
    // Every call must have worked at least once, or the test shows nothing.
    expect(
      seen.keys.where((key) => key.endsWith(' ok')).length,
      17,
      reason: '$seen',
    );
    // ignore: avoid_print, it is asked for
    if (Platform.environment.containsKey('ROUNDS')) print(seen);
  }, timeout: const Timeout(Duration(minutes: 30)));
}
