/// Compares the program with its Python twin.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:devstats/src/cli.dart';
import 'package:devstats/src/excludes.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Into how many suites the cases go.
const int _parts = 6;

/// The tests of one [part]: `twin_<part>_test.dart` share the cases out, and
/// run side by side.
void twinTests(int part) {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '12');
  final random = Random(seed * _parts + part);
  final codes = <Object?, int>{};
  late Process python;
  late StreamIterator<String> answers;

  setUpAll(() async {
    python = await Process.start('python3', ['test/twin_program.py']);
    unawaited(stderr.addStream(python.stderr));
    answers = StreamIterator(
      python.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
  });
  tearDownAll(() async {
    await python.stdin.close();
    if (Platform.environment['SHOW'] != null) stdout.writeln(codes);
  });

  /// Both twins with [words]; the files they write go to a place of their own.
  Future<void> both(List<String> words, double now, Directory place) async {
    final page = File('${place.path}/out/page.html');
    final doc = File('${place.path}/doc.md');
    Future<List<Object?>> withFiles(
      Future<List<Object?>> Function() run,
    ) async {
      for (final file in [page, doc]) {
        if (file.existsSync()) file.deleteSync();
      }
      return [
        ...await run(),
        for (final file in [page, doc])
          if (file.existsSync()) file.readAsStringSync() else null,
      ];
    }

    final want = await withFiles(() async {
      python.stdin.writeln(jsonEncode([words, now, doc.path]));
      if (!await answers.moveNext()) fail('Python has ended at $words');
      return jsonDecode(answers.current) as List<Object?>;
    });
    final got = await withFiles(() async {
      final (out, err) = (StringBuffer(), StringBuffer());
      final code = await runDevstats(
        words,
        environment: {...Platform.environment, 'DEVSTATS_DOC': doc.path},
        now: now,
        out: out,
        err: err,
      );
      return [code, '$out', '$err'];
    });
    expect(got, want, reason: 'seed $seed: $words');
    codes.update(want.first, (many) => many + 1, ifAbsent: () => 1);
  }

  test('made-up repos give the same tables, page and doc', () async {
    for (var round = 0; round < rounds / _parts; round++) {
      final repos = Repos(random);
      for (var at = random.nextInt(5); at >= 0; at--) {
        repos.make('repo$at');
      }
      for (var turn = 0; turn < 3; turn++) {
        final now = noon + random.nextInt(20 * 86400) + random.nextDouble();
        await both(
          [
            'compare',
            if (repos.may(0.9)) ...['--root', repos.src] else '--root=/nowhere',
            if (repos.may(0.3)) ...['--root', '${repos.src}//repo0/'],
            if (repos.may(0.3)) ...['--email', 'Agent@X.pl'],
            if (repos.may(0.2)) ...['--email=ż@x.pl'],
            if (repos.may(0.4)) '--by-repo',
            if (repos.may(0.3)) ...['--by', '${random.nextInt(6) - 2}'],
            if (repos.may(0.6)) '--html=${repos.folder.path}/out/page.html',
            if (repos.may(0.6)) '--write',
          ],
          now,
          repos.folder,
        );
      }
      repos.remove();
    }
  });

  if (part > 0) return;

  test('wrong words and the help are the same', () async {
    final place = Directory.systemTemp.createTempSync('devst');
    addTearDown(() => place.deleteSync(recursive: true));
    for (final words in const [
      <String>[],
      ['-h'],
      ['--help'],
      ['count'],
      ['compare', '-h'],
      ['compare', 'x', '--nope'],
      ['compare', '--root'],
      ['compare', '--by-repo', 'many'],
      ['compare', '--write=1'],
    ]) {
      await both(words, noon.toDouble(), place);
    }
  });

  test('the repos of this PC give the same', () async {
    final home = Platform.environment['HOME']!;
    if (Platform.environment['LIVE'] == null) return;
    final place = Directory.systemTemp.createTempSync('devst');
    addTearDown(() => place.deleteSync(recursive: true));
    await both(
      ['compare', '--root=$home/src', '--by-repo=200', '--write'],
      DateTime.now().millisecondsSinceEpoch / 1000,
      place,
    );
  });

  test('the exclude list is that of Python', () async {
    final done = await Process.run(
      'python3',
      ['-c', 'import json, devstats.excludes as e; print(json.dumps(e.RULES))'],
      environment: {'PYTHONPATH': '..'},
    );
    expect([
      for (final (bucket, rule) in rules) [bucket.name, rule],
    ], jsonDecode('${done.stdout}'));
  });
}
