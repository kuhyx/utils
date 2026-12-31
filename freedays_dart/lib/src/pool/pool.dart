import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:python_compat/python_compat.dart';

/// The pool file is there, but it cannot be read.
class UnreadablePoolException implements Exception {
  /// Says what is wrong in [message].
  UnreadablePoolException(this.message);

  /// The reason, for the person at the terminal.
  final String message;

  @override
  String toString() => message;
}

/// One pool of days: its folder, its clock and the log for its warnings.
///
/// Reading, the audit trail and the sync are extensions on it, one for each
/// job. A test gives its own [directory], so it can never touch the real pool.
class DayPool {
  /// The pool of [app] in `~/.local/share/<app>`, or in [directory].
  DayPool({
    required this.app,
    required this.kind,
    required this.fileName,
    this._directory,
    this.clock = DateTime.now,
    void Function(String line)? log,
  }) : log = log ?? stderr.writeln;

  /// The program, `freedays`; also the name of its folder and its login.
  final String app;

  /// What the pool holds, `free-day`, as its messages say it.
  final String kind;

  /// The name of the log, here and on the server.
  final String fileName;

  final Directory? _directory;

  /// Tells the time.
  final DateTime Function() clock;

  /// Where warnings go.
  final void Function(String line) log;

  /// The folder with every file of the pool.
  Directory get directory {
    final own = _directory;
    if (own != null) return own;
    final home = Platform.environment['HOME'] ?? '';
    if (home.isEmpty) {
      throw UnreadablePoolException('no $kind pool: HOME is not set');
    }
    return Directory('$home/.local/share/$app');
  }

  /// The file [name] of the pool.
  File file(String name) => File('${directory.path}/$name');

  /// The local date. A day off is a thing of the wall calendar, never of UTC.
  Day get today => Day.of(clock());

  /// The id of this device, made on the first call.
  Future<String> actorId() async =>
      (await loadDeviceIdentity(file('device_id'))).deviceId;

  /// The next clock of [node], later than [after] and than all it wrote.
  Hlc tick(String node, Hlc? after) => Hlc.newTick(
    node,
    previous: after,
    wallTimeMsOverride: clock().millisecondsSinceEpoch,
  );
}

/// The log of a [DayPool] on disk.
extension PoolFile on DayPool {
  /// Reads the pool; it is empty when the file is missing or broken.
  ///
  /// Gates ask through this, so it never throws. A broken file is logged, and
  /// then the normal rules apply.
  Future<Log> read() async {
    try {
      return await readStrict();
    } on UnreadablePoolException catch (error) {
      log('$error -- no day in it counts');
      return {};
    }
  }

  /// Reads the pool for a change; a missing file is empty.
  ///
  /// It throws an [UnreadablePoolException] for a broken file: to write over
  /// it would destroy what it still holds.
  Future<Log> readStrict() async {
    final pool = file(fileName);
    final List<int> bytes;
    try {
      bytes = await pool.readAsBytes();
    } on PathNotFoundException {
      return {};
    } on FileSystemException catch (error) {
      throw UnreadablePoolException(
        'the $kind pool ${pool.path} cannot be read: $error',
      );
    }
    try {
      return logFromJson(utf8.decode(bytes));
    } on Object catch (error) {
      // The log is JSON from outside: a wrong shape is a TypeError.
      throw UnreadablePoolException(
        'the $kind pool ${pool.path} is broken: '
        '${error is FormatException ? error.message : error}',
      );
    }
  }

  /// Writes the pool at once or not at all.
  Future<void> write(Log pool) => writeLog(file(fileName), pool);
}
