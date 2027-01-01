/// The same stories on the shell `vm` and on the Dart one: the same words,
/// codes, calls of other programs, and files.
///
/// `SEED=3 ROUNDS=40 dart test` takes other and more random stories.
library;

import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';

import 'stories.dart';
import 'support.dart';

final int _seed = int.parse(Platform.environment['SEED'] ?? '1');
final int _rounds = int.parse(Platform.environment['ROUNDS'] ?? '12');

/// The files of [one] that [other] does not have in the same way.
Map<String, String> _lessThan(
  Map<String, String> one,
  Map<String, String> other,
) => {
  for (final MapEntry(:key, :value) in one.entries)
    if (other[key] != value) key: value,
};

/// Fails with the first line of [what] that is not the same in both.
void _same(String past, String what, String old, String now) {
  if (old == now) return;
  final was = old.split('\n');
  final has = now.split('\n');
  var line = 0;
  while (was.elementAtOrNull(line) == has.elementAtOrNull(line)) {
    line++;
  }
  fail(
    '$past$what, line ${line + 1}\n'
    '  shell: ${was.elementAtOrNull(line)}\n'
    '  dart:  ${has.elementAtOrNull(line)}',
  );
}

/// The stories of `stories.dart`, or the [random] ones: each kind has a suite
/// of its own, and they run side by side.
void twinTests({required bool random}) {
  late Directory folder;
  late Programs programs;

  setUpAll(() async {
    folder = Directory('/tmp').createTempSync('vb.');
    programs = await compile(folder);
  });
  tearDownAll(() => folder.deleteSync(recursive: true));

  Future<void> tell(String name, List<Step> story, int number) async {
    final shell = World('${folder.path}/s$number', programs, isDart: false);
    final dart = World('${folder.path}/d$number', programs, isDart: true);
    final past = StringBuffer('$name\n');
    try {
      for (final step in story) {
        past.writeln('${step.args} ${step.env}');
        step.change?.call(shell);
        step.change?.call(dart);
        if (step.args.isEmpty) continue;
        final [old, now] = await Future.wait([
          shell.run(step.args, environment: step.env),
          dart.run(step.args, environment: step.env),
        ]);
        _same('$past', 'stdout', old.out, now.out);
        _same('$past', 'stderr', old.err, now.err);
        _same('$past', 'the calls', old.calls, now.calls);
        expect(now.code, old.code, reason: '$past');
        // The recorder writes its last line a moment after the end of qemu.
        var was = shell.files();
        var has = dart.files();
        for (var tries = 0; tries < 50; tries++) {
          if (_lessThan(has, was).isEmpty && _lessThan(was, has).isEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 100));
          was = shell.files();
          has = dart.files();
        }
        expect(_lessThan(has, was), _lessThan(was, has), reason: '$past');
      }
    } finally {
      await shell.close();
      await dart.close();
    }
  }

  var number = 0;
  // Most of the time is waiting, so many stories run side by side.
  Future<void> tellAll(Map<String, List<Step>> stories) async {
    final left = stories.entries.toList();
    final wrong = <String>[];
    Future<void> work() async {
      while (left.isNotEmpty) {
        final story = left.removeAt(0);
        try {
          await tell(story.key, story.value, number++);
        } on TestFailure catch (failure) {
          wrong.add('${failure.message}');
        }
      }
    }

    await Future.wait([for (var count = 0; count < 8; count++) work()]);
    if (wrong.isNotEmpty) fail(wrong.join('\n=====\n'));
  }

  if (random) {
    test('random stories', () async {
      final random = Random(_seed);
      await tellAll({
        for (var count = 0; count < _rounds; count++)
          'seed $_seed, story $count': randomStory(random),
      });
    });
    return;
  }

  test('the stories', () async {
    final only = Platform.environment['ONLY'];
    await tellAll({
      for (final MapEntry(:key, :value) in stories.entries)
        if (only == null || key.contains(only)) key: value,
    });
  });
}
