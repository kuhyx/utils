import 'package:sql_drills/src/errors.dart';
import 'package:sql_drills/src/model.dart';
import 'package:sql_drills/src/places.dart';

/// A throwaway database, and a user who can touch nothing else.
abstract interface class Sandbox {
  /// Runs [sql] and gives its rows and the names of its columns.
  Future<Executed> query(String sql);
}

/// One database server in its own container.
abstract interface class Engine {
  /// The name of the container.
  String get container;

  /// The image that the container runs.
  String get image;

  /// Makes or starts the container and waits for the database in it.
  Future<void> ensureRunning({Duration? timeout});

  /// Removes the container with all that is in it.
  Future<void> stop();

  /// Runs [body] in a new database made by [schemaSql], and drops it after.
  Future<T> sandbox<T>(String schemaSql, Future<T> Function(Sandbox box) body);
}

/// The names of a new sandbox.
({String database, String user}) sandboxNames() {
  final suffix = randomHex(4);
  return (database: 'drill_$suffix', user: 'u_$suffix');
}

/// Throws an [EngineError] that starts with [what] when a step has failed.
void checkStep(String what, {required int code, required String err}) {
  if (code != 0) throw EngineError('$what: ${err.trim()}');
}
