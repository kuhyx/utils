/// The log lines of a relay worker, without a secret in them.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart'
    show ConfigException, E2eLockedError, RemoteSyncError;
import 'package:http/http.dart' as http;
import 'package:rtdb_relay_dart/src/rtdb_types.dart';

/// Takes one line; [level] is `INFO`, `WARNING` or `ERROR`.
typedef RelayLog = void Function(String level, String message);

/// Writes `LEVEL message` to stderr, the format of the Python worker.
void logToStderr(String level, String message) =>
    stderr.writeln('$level $message');

/// What went wrong, for a log line.
///
/// Never an error's `toString`: the one of a network error has the request
/// URL in it, whose query is `?auth=<ID token>`. An unknown error gives only
/// its type.
String describeError(Object error) => switch (error) {
  RtdbError(:final message) ||
  RemoteSyncError(:final message) ||
  E2eLockedError(:final message) ||
  ConfigException(:final message) ||
  http.ClientException(:final message) => message,
  _ => '${error.runtimeType}',
};
