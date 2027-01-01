import 'dart:convert';
import 'dart:io';

import 'package:sql_drills/sql_drills.dart';
import 'package:sql_drills/src/csv.dart';
import 'package:sql_drills/src/fixtures.g.dart';
import 'package:test/test.dart';

import '../tool/embed_fixtures.dart';
import 'support.dart';

const String _slug = 'two-sum';

/// What a person reads when the coach of LeetCode is the script [body].
Future<Matcher> _coach(String body) async {
  final world = World(const {});
  addTearDown(world.remove);
  final place = '${world.folder.path}/.local/lib/leetcode-guard/current/bin';
  Directory(place).createSync(recursive: true);
  final program = File('$place/leetcode-coach')
    ..writeAsStringSync('#!/bin/bash\n$body\n');
  Process.runSync('/usr/bin/chmod', ['+x', program.path]);
  try {
    await SqlDrills(environment: world.home).runProblem(_slug, 'SELECT 1');
  } on SqlDrillsError catch (error) {
    return equals(error.message);
  }
  return equals('');
}

void main() {
  World world([Plan plan = const {}]) {
    final made = World(plan);
    addTearDown(made.remove);
    return made;
  }

  test('the drills in the library are the files of the Python one', () {
    expect(
      fixtures,
      fixtureFiles(),
      reason: 'run `dart run tool/embed_fixtures.dart`',
    );
  });

  test('digits of other scripts are text, and so is a huge exponent', () {
    expect(canonicalCell('٣.0', Dialect.mysql), '٣.0');
    expect(canonicalCell('1e1000000', Dialect.mysql), '1e1000000');
    expect(canonicalCell('3.0', Dialect.mysql), '3');
  });

  test('a cell of any length is read', () {
    final long = 'x' * 200000;
    expect(parseCsv('a,"$long"\n'), [
      ['a', long],
    ]);
  });

  test('bytes that are not UTF-8 show as U+FFFD', () async {
    final user = world({'heads': (code: 0, out: 'a\n', err: '')});
    File('${user.folder.path}/rows.out').writeAsBytesSync([0xff, 0x0a]);
    File('${user.folder.path}/rows.err').writeAsStringSync('');
    File('${user.folder.path}/rows.code').writeAsStringSync('0');
    final run = await SqlDrills(
      environment: user.home,
    ).run('01_pivot_sum', 'SELECT 1');
    expect(run.rows, [
      ['\ufffd'],
    ]);
  });

  test('expect_error is true or false, nothing else', () {
    expect(
      () => DrillSpec.fromJson(const {
        'kind': 'predict',
        'topic': 'pivot',
        'title': 'A',
        'task_md': 'B',
        'schema_sql': 'C',
        'reference_sql': 'D',
        'expect_error': 'no',
      }),
      throwsA(isA<SpecError>()),
    );
  });

  test('a broken drill is named', () {
    final user = world();
    final folder = Directory('${user.folder.path}/data/drills/my_drill')
      ..createSync(recursive: true);
    File('${folder.path}/meta.json').writeAsStringSync('{"topic": 3}');
    expect(
      SqlDrills(environment: user.home).list,
      throwsA(
        isA<BrokenDrillError>().having(
          (error) => error.message,
          'message',
          contains('my_drill'),
        ),
      ),
    );
  });

  test('a new password is only for this user', () async {
    final user = world();
    final file = File('${user.folder.path}/config/root_password')..deleteSync();
    await SqlDrills(
      environment: user.home,
    ).run('01_pivot_sum', 'SELECT 1').then<void>((_) {});
    expect(file.statSync().mode & 0x1ff, 0x180);
    expect(base64Url.decode(file.readAsStringSync().trim()), hasLength(24));
    expect(file.parent.listSync(), hasLength(1));
  });

  test('the coach fetches a statement, or its words say why not', () async {
    expect(
      'problem $_quoted is unknown or premium-only (paste the statement)',
      await _coach('exit 2'),
    );
    expect(
      'fetching $_quoted failed: no net',
      await _coach('echo " no net " >&2; exit 1'),
    );
    final missing = SqlDrills(environment: world().home);
    await expectLater(
      missing.runProblem(_slug, 'SELECT 1'),
      throwsA(isA<ProblemUnavailableError>()),
    );
    // The words come back as the statement, which has no examples.
    final read = await _coach(r'echo "$@"');
    expect(
      () => Problem.parse('fetch $_slug --lang mysql'),
      throwsA(isA<NoExamplesError>().having((e) => e.message, '', read)),
    );
  });
}

const String _quoted = "'$_slug'";
