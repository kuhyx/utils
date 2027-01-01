import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/csv.dart';
import 'package:sql_drills/src/docker.dart';
import 'package:sql_drills/src/model.dart';
import 'package:sql_drills/src/normalize.dart';
import 'package:sql_drills/src/sandbox.dart';

/// NULL travels as this, so that it is not an empty text.
const String _nullMark = r'\N';
const String _noCommands = 'psql meta-commands (backslash) are not allowed';

/// The one long-lived PostgreSQL container.
///
/// It is apart from MySQL on purpose: no port and no shared network, so only
/// `docker exec` gets to the server, by the socket inside, which trusts it.
final class PostgresEngine implements Engine {
  /// The PostgreSQL of [docker].
  const PostgresEngine(this.docker, {required this.pause});

  /// The command that gets to the container.
  final Docker docker;

  /// Time between two looks at a server that starts.
  final Duration pause;

  @override
  String get container => 'sql-drills-postgres';
  @override
  String get image => 'postgres:18.6';

  /// How long a query may take.
  static const Duration queryTimeout = Duration(seconds: 30);

  @override
  Future<void> ensureRunning({Duration? timeout}) async {
    await docker.start(
      container,
      () => docker.run([
        ...['run', '-d', '--name', container],
        ...['--tmpfs', '/var/lib/postgresql:rw,size=512m,mode=1777'],
        ...['--memory', '1500m'],
        ...['-e', 'POSTGRES_HOST_AUTH_METHOD=trust', image],
      ]),
    );
    await waitUntil(
      _isReady,
      label: 'PostgreSQL',
      timeout: timeout ?? const Duration(seconds: 60),
      pause: pause,
    );
  }

  @override
  Future<void> stop() => docker.run(['rm', '-f', container]);

  /// Asks over TCP: the server that fills a new container has the socket only.
  Future<bool> _isReady() async {
    final answer = await docker.run([
      ...['exec', container, 'pg_isready', '-h127.0.0.1', '-q'],
    ]);
    return answer.code == 0;
  }

  /// Runs each of [commands] as its own `psql -c`, CSV out; the first that
  /// fails ends it.
  Future<Finished> runSql(
    List<String> commands, {
    String database = 'postgres',
    String user = 'postgres',
    bool header = false,
  }) => docker.query([
    ...['exec', '-i', container, 'psql', '-X', '-q', '--csv'],
    ...['-v', 'ON_ERROR_STOP=1', '-P', 'null=$_nullMark'],
    ...['-U', user, '-d', database],
    if (!header) '-t',
    for (final command in commands) ...['-c', command],
  ], timeout: queryTimeout);

  @override
  Future<T> sandbox<T>(
    String schemaSql,
    Future<T> Function(Sandbox box) body,
  ) async {
    final (:database, :user) = sandboxNames();
    try {
      final made = await runSql([
        'CREATE ROLE $user LOGIN',
        'CREATE DATABASE $database OWNER $user',
        'REVOKE ALL ON DATABASE $database FROM PUBLIC',
        "ALTER ROLE $user SET statement_timeout = '20s'",
      ]);
      checkStep('could not create sandbox', code: made.code, err: made.err);
      final loaded = await runSql([schemaSql], database: database, user: user);
      checkStep('drill schema failed', code: loaded.code, err: loaded.err);
      return await body(_PostgresSandbox(this, database, user));
    } finally {
      await runSql([
        'DROP DATABASE IF EXISTS $database WITH (FORCE)',
        'DROP ROLE IF EXISTS $user',
      ]);
    }
  }
}

final class _PostgresSandbox implements Sandbox {
  const _PostgresSandbox(this._engine, this._database, this._user);

  final PostgresEngine _engine;
  final String _database;
  final String _user;

  @override
  Future<Executed> query(String sql) async {
    // `psql -c '\!'` runs a shell.
    if (stripLeft(sql).startsWith(r'\')) {
      return const Executed.failed(_noCommands);
    }
    final done = await _engine.runSql(
      [sql],
      database: _database,
      user: _user,
      header: true,
    );
    if (done.code != 0) return Executed.failed(pythonStrip(done.err));
    final records = [
      for (final record in parseCsv(done.out))
        [
          for (final cell in record)
            if (cell == _nullMark) 'NULL' else cell,
        ],
    ];
    if (records.isEmpty) return const Executed(rows: []);
    return Executed(rows: records.sublist(1), columns: records.first);
  }
}
