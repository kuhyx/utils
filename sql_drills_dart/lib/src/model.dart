/// Rows of text cells; SQL NULL is `NULL`.
typedef Rows = List<List<String>>;

/// One cell that differs: row, column, what was expected and what came.
typedef CellDiff = ({int row, int column, String? expected, String? actual});

/// The topics of drills, in the order in which they are learned.
const List<String> topics = [
  ...['basics', 'pivot', 'dates', 'number-format'],
  ...['joins-null', 'group-having', 'window', 'strings'],
];

/// The kinds of drills: write a query, or predict what one prints.
const List<String> kinds = ['write', 'predict'];

/// A drill as a list shows it.
final class DrillMeta {
  /// A drill from its parts.
  const DrillMeta({
    required this.id,
    required this.title,
    required this.topic,
    required this.kind,
    required this.source,
  });

  /// The name of its folder.
  final String id;

  /// The heading of the task.
  final String title;

  /// One of [topics].
  final String topic;

  /// One of [kinds].
  final String kind;

  /// `builtin` or `generated`.
  final String source;
}

/// The columns and rows of a table.
final class Grid {
  /// A table from its parts.
  const Grid(this.columns, this.rows);

  /// The names of the columns.
  final List<String> columns;

  /// The rows of cells.
  final Rows rows;
}

/// A drill without its solution: no type here can hold one.
final class Drill {
  /// A drill from its parts.
  const Drill({
    required this.meta,
    required this.task,
    required this.schemaSql,
    required this.tables,
    required this.expectedPreview,
    required this.query,
  });

  /// What a list shows of it.
  final DrillMeta meta;

  /// The task as markdown.
  final String task;

  /// Makes and fills the tables.
  final String schemaSql;

  /// The tables, by name.
  final Map<String, Grid> tables;

  /// The first rows, for a drill that asks for a query; else empty.
  final Rows expectedPreview;

  /// The query to predict, or null.
  final String? query;
}

/// Two lists of rows side by side.
final class Comparison {
  /// The outcome from its parts.
  const Comparison({
    required this.match,
    this.cellDiff = const [],
    this.extraRows = const [],
    this.missingRows = const [],
  });

  /// Whether both sides are the same.
  final bool match;

  /// The cells that differ.
  final List<CellDiff> cellDiff;

  /// Rows that nobody expected.
  final Rows extraRows;

  /// Rows that did not come.
  final Rows missingRows;
}

/// What a query gave, next to what it should give.
final class RunResult {
  /// The result from its parts.
  const RunResult({
    required this.ok,
    required this.error,
    required this.columns,
    required this.rows,
    required this.expectedRows,
    required this.comparison,
    this.remark,
  });

  /// Whether the database ran the query.
  final bool ok;

  /// The words of the database when it failed.
  final String? error;

  /// The names of the columns.
  final List<String> columns;

  /// The rows of cells.
  final Rows rows;

  /// The rows that it should give.
  final Rows expectedRows;

  /// Both sides next to each other.
  final Comparison comparison;

  /// For example, that the statement leaves out columns.
  final String? remark;

  /// Whether both sides are the same.
  bool get match => comparison.match;
}

/// A prediction next to what the query really prints.
final class PredictionResult {
  /// The result from its parts.
  const PredictionResult({
    required this.comparison,
    required this.actualRows,
    required this.error,
  });

  /// Both sides next to each other.
  final Comparison comparison;

  /// The rows that the query prints.
  final Rows actualRows;

  /// The words of MySQL, for a query that fails.
  final String? error;

  /// Whether both sides are the same.
  bool get match => comparison.match;
}

/// What the database made of one query.
final class Executed {
  /// A query that ran.
  const Executed({required this.rows, this.columns = const []})
    : ok = true,
      error = null,
      code = null;

  /// The database refused it, with [error] as its words.
  const Executed.failed(String this.error, [this.code])
    : ok = false,
      rows = const [],
      columns = const [];

  /// Whether the database ran it.
  final bool ok;

  /// The words of the database when it failed.
  final String? error;

  /// The error number of MySQL; PostgreSQL has none.
  final int? code;

  /// The rows of cells.
  final Rows rows;

  /// The names of the columns.
  final List<String> columns;
}
