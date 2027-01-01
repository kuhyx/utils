@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/sql_drills.dart';
import 'package:sql_drills/src/csv.dart';
import 'package:sql_drills/src/mysql.dart';
import 'package:sql_drills/src/statement_text.dart';
import 'package:test/test.dart';

import 'support.dart';

Map<String, Object?> _comparison(Comparison got) => {
  'match': got.match,
  'cell_diff': [
    for (final one in got.cellDiff)
      [one.row, one.column, one.expected, one.actual],
  ],
  'extra_rows': got.extraRows,
  'missing_rows': got.missingRows,
};

Map<String, Object?> _table(Grid grid) => {
  'columns': grid.columns,
  'rows': grid.rows,
};

Map<String, Object?> _meta(DrillMeta meta) => {
  'id': meta.id,
  'title': meta.title,
  'topic': meta.topic,
  'kind': meta.kind,
  'source': meta.source,
};

Map<String, Object?> _drill(Drill drill) => {
  'meta': _meta(drill.meta),
  'task_md': drill.task,
  'schema_sql': drill.schemaSql,
  'tables': {
    for (final MapEntry(:key, :value) in drill.tables.entries)
      key: _table(value),
  },
  'expected_preview': drill.expectedPreview,
  'query': drill.query,
};

Map<String, Object?> _run(RunResult run) => {
  'ok': run.ok,
  'error': run.error,
  'columns': run.columns,
  'rows': run.rows,
  'expected_rows': run.expectedRows,
  ..._comparison(run.comparison),
  'note': run.remark,
};

Object? _statement(String text, Dialect dialect) {
  final problem = Problem.parse(text);
  return [
    {
      'schemas': {
        for (final MapEntry(:key, :value) in problem.schemas.entries)
          key: [
            for (final one in value) [one.name, one.type],
          ],
      },
      'examples': [
        for (final one in problem.examples)
          {
            'inputs': {
              for (final MapEntry(:key, :value) in one.inputs.entries)
                key: _table(value),
            },
            'expected': _table(one.expected),
          },
      ],
      'ordered': problem.ordered,
    },
    [for (final one in problem.examples) problem.schemaSql(one, dialect)],
  ];
}

Future<Object?> _whole(Map<String, String> home, List<Object?> words) async {
  final drills = SqlDrills(
    environment: home,
    fetch: (slug, dialect) async => '$slug${dialect.name}',
  );
  switch (words) {
    case ['start', final String dialect]:
      await drills
          .engine(Dialect.of(dialect))
          .ensureRunning(timeout: Duration.zero);
      return null;
    case ['stop', final String dialect]:
      await drills.engine(Dialect.of(dialect)).stop();
      return null;
    case ['list_drills']:
      return drills.list().map(_meta).toList();
    case ['get_drill', final String key]:
      return _drill(drills.drill(key));
    case ['run', final String key, final String sql, final String dialect]:
      return _run(await drills.run(key, sql, dialect: Dialect.of(dialect)));
    case ['problem', final String text, final String sql, final String dialect]:
      final runs = await drills.runProblem(
        text,
        sql,
        dialect: Dialect.of(dialect),
      );
      return runs.map(_run).toList();
    case ['check_prediction', final String key, final List<List<String>> grid]:
      final got = drills.checkPrediction(key, grid);
      return {
        ..._comparison(got.comparison),
        'actual_rows': got.actualRows,
        'error': got.error,
      };
    case ['save_generated', final Map<String, Object?> spec]:
      return await drills.save(DrillSpec.fromJson(spec));
  }
  throw ArgumentError('$words');
}

Future<Object?> _ours(String name, List<Object?> args) async {
  try {
    return switch ((name, args)) {
      ('canon', [final String cell, final String dialect]) => canonicalCell(
        cell,
        Dialect.of(dialect),
      ),
      (
        'results',
        [
          final Rows expected,
          final Rows actual,
          final String dialect,
          final bool ordered,
          final bool subset,
        ],
      ) =>
        _comparison(
          compareResults(
            expected,
            actual,
            Dialect.of(dialect),
            ordered: ordered,
            subset: subset,
          ),
        ),
      ('compare', [final Rows expected, final Rows actual]) => _comparison(
        compareRows(expected, actual),
      ),
      ('grid', [final Rows grid]) => cleanGrid(grid),
      ('rows', [final String text]) => parseRows(text),
      ('text', [final String text]) => plainStatement(text),
      ('unescape', [final String text]) => unescapeHtml(text),
      ('csv', [final String text]) => parseCsv(text),
      ('statement', [final String text, final String dialect]) => _statement(
        text,
        Dialect.of(dialect),
      ),
      ('meta', [final String sql]) => hasClientCommand(sql),
      ('literal', [final String cell, final String dialect]) => Dialect.of(
        dialect,
      ).literal(cell),
      ('name', [final String cell, final String dialect]) => Dialect.of(
        dialect,
      ).quoteName(cell),
      ('type', [final String cell, final String dialect]) => Dialect.of(
        dialect,
      ).typeOf(cell),
      ('postgres', [final String sql]) => toPostgres(sql),
      ('check', [final String dialect]) => Dialect.of(dialect).name,
      _ => throw ArgumentError(name),
    };
  } on SqlDrillsError catch (error) {
    return {'error': error.message};
  }
}

void main() {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '60');
  final made = Maker(Random(seed));
  final told = <String, int>{};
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
    if (Platform.environment['SHOW'] != null) stdout.writeln(told);
  });

  Future<Object?> theirs(List<Object?> request) async {
    python.stdin.writeln(pythonJsonEncode(request));
    if (!await answers.moveNext()) fail('Python has ended at $request');
    return jsonDecode(answers.current);
  }

  void count(String name, Object? answer) {
    final failed = answer is Map && answer.containsKey('error');
    final key = '$name ${failed && answer.length == 1 ? 'refused' : 'done'}';
    told.update(key, (many) => many + 1, ifAbsent: () => 1);
  }

  for (final MapEntry(key: name, value: arguments) in made.calls.entries) {
    test(name, () async {
      for (var round = 0; round < rounds * 5; round++) {
        final args = arguments();
        final want = await theirs([name, ...args]);
        final got = jsonDecode(jsonEncode(await _ours(name, args)));
        expect(got, want, reason: 'seed $seed, round $round: $name $args');
        count(name, want);
      }
    });
  }

  test('whole calls with a fake docker', () async {
    for (var round = 0; round < rounds; round++) {
      final plan = made.plan();
      final (mine, other) = (World(plan), World(plan));
      for (final words in made.words()) {
        final reason = 'seed $seed, round $round: $words\n$plan';
        final want = await theirs(['whole', other.home, words]);
        Object? got;
        try {
          got = await _whole(mine.home, words);
        } on SqlDrillsError catch (error) {
          got = {'error': error.message};
        }
        expect(jsonDecode(jsonEncode(got)), want, reason: reason);
        expect(mine.calls, other.calls, reason: reason);
        expect(mine.saved, other.saved, reason: reason);
        count('${words.first}', want);
      }
      mine.remove();
      other.remove();
    }
  });

  test('the drills of this PC read the same', () async {
    final real = Platform.environment['HOME']!;
    final home = {'HOME': real, 'PATH': '/nowhere'};
    final drills = SqlDrills(environment: home);
    final listed = drills.list();
    expect(
      jsonDecode(jsonEncode(listed.map(_meta).toList())),
      await theirs([
        'whole',
        home,
        ['list_drills'],
      ]),
    );
    for (final meta in listed) {
      expect(
        jsonDecode(jsonEncode(_drill(drills.drill(meta.id)))),
        await theirs([
          'whole',
          home,
          ['get_drill', meta.id],
        ]),
      );
    }
  });
}
