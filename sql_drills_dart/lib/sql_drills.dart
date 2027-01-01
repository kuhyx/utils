/// SQL drills for MySQL and PostgreSQL: each query runs in a throwaway
/// database in a container, and is graded against known rows.
library;

export 'src/canon.dart';
export 'src/dialect.dart';
export 'src/drills.dart';
export 'src/errors.dart';
export 'src/model.dart';
export 'src/mysql.dart' show MysqlSandbox;
export 'src/normalize.dart' show cleanGrid, compareRows, parseRows;
export 'src/problem.dart' show DeclaredColumn, Example, Problem;
export 'src/sandbox.dart' show Engine, Sandbox;
export 'src/spec.dart' show DrillSpec;
export 'src/statement_text.dart' show unescapeHtml;
