import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/canon.dart';
import 'package:sql_drills/src/dialect.dart';
import 'package:sql_drills/src/docker.dart';
import 'package:sql_drills/src/errors.dart';
import 'package:sql_drills/src/judge.dart';
import 'package:sql_drills/src/model.dart';
import 'package:sql_drills/src/mysql.dart';
import 'package:sql_drills/src/normalize.dart';
import 'package:sql_drills/src/places.dart';
import 'package:sql_drills/src/postgres.dart';
import 'package:sql_drills/src/problem.dart';
import 'package:sql_drills/src/sandbox.dart';
import 'package:sql_drills/src/spec.dart';
import 'package:sql_drills/src/store.dart';

/// Gets the statement of a problem by its slug.
typedef FetchStatement = Future<String> Function(String slug, Dialect dialect);

final RegExp _url = RegExp(r'leetcode\.(?:com|cn)/problems/([a-z0-9-]+)');
final RegExp _bare = RegExp(r'^[a-z0-9-]+$');

/// The drills of this user and the databases that grade them.
final class SqlDrills {
  /// [environment] stands in for that of this process, and [pause] is the time
  /// between two looks at a database that starts.
  SqlDrills({
    Map<String, String>? environment,
    FetchStatement? fetch,
    Duration pause = const Duration(seconds: 1),
  }) : this._(Places(environment ?? Platform.environment), fetch, pause);

  SqlDrills._(this._places, this._fetch, Duration pause)
    : _mysql = MysqlEngine(Docker(_places.environment), _places, pause: pause),
      _postgres = PostgresEngine(Docker(_places.environment), pause: pause);

  final Places _places;
  final FetchStatement? _fetch;
  final MysqlEngine _mysql;
  final PostgresEngine _postgres;

  /// The folder of what was made on this PC.
  String get dataFolder => _places.data;

  /// The server of [dialect]: start it before the first query.
  Engine engine(Dialect dialect) => switch (dialect) {
    Dialect.mysql => _mysql,
    Dialect.postgresql => _postgres,
  };

  List<StoredDrill> get _all => [
    ...builtinDrills,
    ...drillsIn(_places.generated),
  ];

  /// The built-in drills and then the made-up ones.
  List<DrillMeta> list() => [for (final drill in _all) drill.meta];

  /// The drill of that id, or of the number of a built-in one.
  Drill drill(String key) => findDrill(_all, key).shown;

  /// Grades [sql] against the rows of a drill.
  ///
  /// MySQL is judged by its print. PostgreSQL prints other formats, so there
  /// the values count; the expected rows are those of MySQL.
  Future<RunResult> run(
    String key,
    String sql, {
    Dialect dialect = Dialect.mysql,
  }) async {
    final drill = findDrill(_all, key);
    final schema = drill.text('schema.sql');
    final expected = drill.expectedRows;
    if (dialect == Dialect.postgresql) {
      final done = await _postgres.sandbox(
        toPostgres(schema),
        (box) => box.query(sql),
      );
      final got = compareResults(expected, done.rows, dialect, ordered: true);
      return resultOf(
        done,
        expected: expected,
        comparison: Comparison(
          match: done.ok && got.match,
          cellDiff: got.cellDiff,
          extraRows: got.extraRows,
          missingRows: got.missingRows,
        ),
      );
    }
    final done = await _mysql.sandbox(schema, (box) => box.query(sql));
    final failsRightly = drill.errorCode != null && done.code != null;
    final rows = failsRightly ? _errorRow(done.code) : done.rows;
    return resultOf(
      done,
      rows: rows,
      expected: expected,
      comparison: compareRows(expected, rows),
    );
  }

  Rows _errorRow(int? code) => [
    ['ERROR $code'],
  ];

  /// Compares a typed [grid] with what the query of a drill prints.
  PredictionResult checkPrediction(String key, Rows grid) {
    final drill = findDrill(_all, key);
    if (drill.meta.kind != 'predict') {
      throw DrillKindError('$key is a write drill; use run()');
    }
    var typed = cleanGrid(grid);
    final words = typed.expand((row) => row).where((cell) => cell.isNotEmpty);
    if (drill.errorCode != null &&
        words.length == 1 &&
        words.first.toLowerCase() == 'error') {
      typed = _errorRow(drill.errorCode);
    }
    final expected = drill.expectedRows;
    return PredictionResult(
      comparison: compareRows(expected, typed),
      actualRows: expected,
      error: drill.error,
    );
  }

  /// Checks a made-up drill with MySQL and saves it; gives its id, or throws a
  /// [SpecError].
  Future<String> save(DrillSpec spec) =>
      saveSpec(_mysql, _places.generated, spec);

  /// Runs [sql] on every example of a LeetCode problem, each in a new database.
  ///
  /// [problem] is a slug, a URL or the statement itself, markdown or HTML.
  Future<List<RunResult>> runProblem(
    String problem,
    String sql, {
    Dialect dialect = Dialect.mysql,
  }) async {
    final slug = _slugOf(problem);
    final statement = slug == null
        ? problem
        : await (_fetch ?? _fetchByCoach)(slug, dialect);
    final parsed = Problem.parse(statement);
    return [
      for (final example in parsed.examples)
        judge(
          await engine(dialect).sandbox(
            parsed.schemaSql(example, dialect),
            (box) => box.query(sql),
          ),
          example,
          dialect,
          ordered: parsed.ordered,
        ),
    ];
  }

  /// The statement from `leetcode-coach fetch`, the coach's own program.
  Future<String> _fetchByCoach(String slug, Dialect dialect) async {
    final named = pythonReprOf(slug);
    final program =
        '${_places.home}/.local/lib/leetcode-guard/current/bin/leetcode-coach';
    if (!File(program).existsSync()) {
      throw ProblemUnavailableError('cannot fetch $named: $program is missing');
    }
    final Finished? done;
    try {
      done = await runProgram(
        program,
        ['fetch', slug, '--lang', dialect.name],
        environment: _places.environment,
        timeout: const Duration(seconds: 60),
      );
    } on ProcessException catch (error) {
      throw ProblemUnavailableError('fetching $named failed: ${error.message}');
    }
    return switch (done) {
      null => throw ProblemUnavailableError(
        'fetching $named failed: no answer in 60s',
      ),
      (code: 0, :final out, err: _) =>
        out.endsWith('\n') ? out.substring(0, out.length - 1) : out,
      (code: 2, out: _, err: _) => throw ProblemUnavailableError(
        'problem $named is unknown or premium-only (paste the statement)',
      ),
      (code: _, out: _, :final err) => throw ProblemUnavailableError(
        'fetching $named failed: ${pythonStrip(err)}',
      ),
    };
  }
}

String? _slugOf(String text) {
  final one = pythonStrip(text);
  if (one.contains(RegExp('[\n ]'))) return null;
  return _url.firstMatch(one)?[1] ?? (_bare.hasMatch(one) ? one : null);
}
