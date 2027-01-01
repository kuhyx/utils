import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/docker.dart';
import 'package:sql_drills/src/errors.dart';
import 'package:sql_drills/src/model.dart';
import 'package:sql_drills/src/normalize.dart';
import 'package:sql_drills/src/places.dart';
import 'package:sql_drills/src/sandbox.dart';

const String _network = 'sql-drills-net';

/// SQL of a learner runs as this user of the system (nobody): no root shell
/// and no way to the files of the database.
const String _learner = '65534';

/// The client reads the root password here, never from its arguments.
const String _passwordVariable = 'MYSQL_PWD';
const int _snapshotRows = 200;
const String _limit = 'SET SESSION max_execution_time=20000; ';
const String _noCommands = 'mysql client commands (backslash) are not allowed';
const String _columnsSql =
    'SELECT table_name, column_name FROM information_schema.columns '
    'WHERE table_schema = DATABASE() ORDER BY table_name, ordinal_position;';

final RegExp _command = pythonRegExp(r'(?:^|\r)[\s\ufeff]*\\', multiLine: true);
final RegExp _code = RegExp('ERROR ([0-9]+)');

/// Whether a line starts with a backslash, after blanks or a byte order mark.
///
/// `\!` of the client runs a shell. `--binary-mode` already makes an error of
/// every such command; this keeps them from getting there at all.
bool hasClientCommand(String sql) => _command.hasMatch(sql);

/// The one long-lived MySQL container.
final class MysqlEngine implements Engine {
  /// The MySQL of [docker], with the password from [places].
  const MysqlEngine(this.docker, this.places, {required this.pause});

  /// The command that gets to the container.
  final Docker docker;

  /// Where the root password is.
  final Places places;

  /// Time between two looks at a server that starts.
  final Duration pause;

  @override
  String get container => 'sql-drills-mysql';
  @override
  String get image => 'mysql:8.0.33';

  /// How long a query may take.
  static const Duration queryTimeout = Duration(seconds: 30);

  @override
  Future<void> ensureRunning({Duration? timeout}) async {
    await docker.start(container, _create);
    await waitUntil(
      _isReady,
      label: 'MySQL',
      timeout: timeout ?? const Duration(seconds: 45),
      pause: pause,
    );
    await _secureRoot();
  }

  @override
  Future<void> stop() => docker.run(['rm', '-f', container]);

  Future<bool> _isReady() async {
    final answer = await docker.run([
      ...['exec', container, 'mysqladmin', 'ping'],
      ...['-h127.0.0.1', '-uroot', '--silent'],
    ]);
    return answer.code == 0;
  }

  Future<Finished> _create() async {
    final net = await docker.run(['network', 'inspect', _network]);
    return await docker.run(
      [
        ...['run', '-d', '--name', container],
        ...['--tmpfs', '/var/lib/mysql:rw,size=512m', '--memory', '1500m'],
        ...['-e', 'MYSQL_ROOT_PASSWORD'],
        if (net.code == 0) ...['--network', _network, '--network-alias', 'db'],
        image,
      ],
      extra: {'MYSQL_ROOT_PASSWORD': places.rootPassword()},
    );
  }

  /// Gives root our password if it has none.
  ///
  /// A container from before the password is changed while it runs: its
  /// databases live in memory and would be lost with it.
  Future<void> _secureRoot() async {
    if ((await runSql('SELECT 1;')).code == 0) return;
    final password = places.rootPassword();
    final done = await docker.query(
      ['exec', '-i', container, 'mysql', '-uroot'],
      stdin: [
        for (final host in ['localhost', '%'])
          "ALTER USER IF EXISTS 'root'@'$host' IDENTIFIED BY '$password'; ",
      ].join(),
      timeout: queryTimeout,
    );
    if (done.code == 0) return;
    throw EngineError(
      'MySQL root rejects the stored password and is not passwordless: '
      '${done.err.trim()}; remove $container to start over',
    );
  }

  /// Runs [sql] through the `mysql` client; only root gets the password.
  Future<Finished> runSql(
    String sql, {
    String? database,
    String user = 'root',
    bool headers = false,
  }) {
    final root = user == 'root';
    return docker.query(
      [
        ...['exec', '-i'],
        ...root ? ['-e', _passwordVariable] : ['-u', _learner],
        ...[container, 'mysql', '-u$user', '--binary-mode'],
        ...['--default-character-set=utf8mb4', '-B'],
        if (!headers) '-N',
        ?database,
      ],
      stdin: sql,
      timeout: queryTimeout,
      extra: root ? {_passwordVariable: places.rootPassword()} : const {},
    );
  }

  @override
  Future<T> sandbox<T>(
    String schemaSql,
    Future<T> Function(MysqlSandbox box) body,
  ) async {
    final (:database, :user) = sandboxNames();
    try {
      final made = await runSql(
        "CREATE DATABASE `$database`; CREATE USER '$user'@'localhost'; "
        "GRANT ALL ON `$database`.* TO '$user'@'localhost';",
      );
      checkStep('could not create sandbox', code: made.code, err: made.err);
      final loaded = await runSql(schemaSql, database: database, user: user);
      checkStep('drill schema failed', code: loaded.code, err: loaded.err);
      return await body(MysqlSandbox(this, database, user));
    } finally {
      await runSql(
        'DROP DATABASE IF EXISTS `$database`; '
        "DROP USER IF EXISTS '$user'@'localhost';",
      );
    }
  }
}

/// A throwaway MySQL database.
final class MysqlSandbox implements Sandbox {
  /// A database that [MysqlEngine.sandbox] has made.
  const MysqlSandbox(this._engine, this.database, this.user);

  final MysqlEngine _engine;

  /// The name of the database.
  final String database;

  /// The only user who can get to it.
  final String user;

  Future<Finished> _run(String sql, {required bool headers}) =>
      hasClientCommand(sql)
      ? Future.syncValue((code: 1, out: '', err: _noCommands))
      : _engine.runSql(
          '$_limit$sql',
          database: database,
          user: user,
          headers: headers,
        );

  /// Runs [sql]; the names of the columns stay out.
  Future<Executed> execute(String sql) async {
    final done = await _run(sql, headers: false);
    if (done.code == 0) return Executed(rows: parseRows(done.out));
    final error = pythonStrip(done.err);
    final code = _code.firstMatch(error)?[1];
    return Executed.failed(error, code == null ? null : int.parse(code));
  }

  @override
  Future<Executed> query(String sql) async {
    final done = await execute(sql);
    if (!done.ok || done.rows.isEmpty) return done;
    return Executed(
      rows: done.rows,
      columns: await _columnsOf(sql, done.rows.length),
    );
  }

  /// The names of the columns; one may have a line end in it.
  Future<List<String>> _columnsOf(String sql, int rowCount) async {
    final lines = pythonSplitLines((await _run(sql, headers: true)).out);
    final head = lines.length - rowCount;
    return head > 0 ? lines.sublist(0, head).join('\n').split('\t') : const [];
  }

  /// Every table with its first rows.
  Future<Map<String, Grid>> tables() async {
    final listing = await execute(_columnsSql);
    if (!listing.ok) {
      throw EngineError('could not list tables: ${listing.error}');
    }
    final columns = <String, List<String>>{};
    for (final row in listing.rows) {
      if (row.length != 2) throw const EngineError('could not list tables');
      (columns[row[0]] ??= []).add(row[1]);
    }
    return {
      for (final MapEntry(:key, :value) in columns.entries)
        key: await _table(key, value),
    };
  }

  Future<Grid> _table(String name, List<String> columns) async {
    final got = await execute('SELECT * FROM `$name` LIMIT $_snapshotRows;');
    if (got.ok) return Grid(columns, got.rows);
    throw EngineError('could not read table $name: ${got.error}');
  }
}
