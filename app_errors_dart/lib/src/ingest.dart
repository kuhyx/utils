import 'dart:io';

import 'package:app_errors/src/origin.dart';
import 'package:app_errors/src/rtdb.dart';
import 'package:app_errors/src/spool.dart';
import 'package:app_errors/src/store.dart';
import 'package:python_compat/python_compat.dart';

/// Where the state, the reports of the board, the spool and the checkouts are.
class Paths {
  /// Every path by hand, for tests.
  const Paths({
    required this.state,
    required this.reports,
    required this.spool,
    required this.sources,
  });

  /// Those of this user: below `$XDG_STATE_HOME`, else `~/.local/state`.
  factory Paths.ofUser() {
    final home = Platform.environment['HOME'] ?? '';
    final given = Platform.environment['XDG_STATE_HOME'] ?? '';
    final base = given.isEmpty ? '$home/.local/state' : given;
    return Paths(
      state: File('$base/app-errors-ingest/state.json'),
      reports: Directory('$base/app-errors'),
      spool: Directory('$base/app-errors-spool'),
      sources: Directory('$home/src'),
    );
  }

  /// The file of the state.
  final File state;

  /// Where the board reads `<app>.json`.
  final Directory reports;

  /// Where the apps of this PC report.
  final Directory spool;

  /// The origin of `<sources>/<app>` names the repo of a report without one.
  final Directory sources;
}

/// What one run did; a failure of the database does not stop the spool.
typedef Summary = ({int merged, String? rtdbError});

typedef _Entry = ({String app, String id, Object? entry});

/// The reports in the database, as they are at `/<app>/errors/<device>/<id>`.
Future<List<_Entry>> _entriesOf(Rtdb db) async {
  final top = await db.get('', shallow: true);
  return [
    if (top is Map<String, Object?>)
      for (final app
          in top.keys.where(appName.hasMatch).toList()
            ..sort(compareByCodePoint))
        if (await db.get('$app/errors') case final Map<String, Object?> devices)
          for (final MapEntry(key: device, value: entries) in devices.entries)
            if (entries is Map<String, Object?>)
              for (final MapEntry(key: id, value: entry) in entries.entries)
                (app: app, id: '$device/$id', entry: entry),
  ];
}

/// Takes in all reports once and writes those of the board.
///
/// A report goes from the database and the spool only after the state that
/// counts it is saved. With [keep] those of the database stay.
Future<Summary> ingest(Paths paths, Rtdb? db, {bool keep = false}) async {
  var found = <_Entry>[];
  String? failure;
  try {
    if (db != null) found = await _entriesOf(db);
  } on RtdbException catch (error) {
    failure = error.message;
  }
  // Read after the network: a `resolve` made meanwhile stays.
  final state = ErrorState.load(paths.state);
  final spool = Spool(paths.spool);
  final repos = <String, String>{};
  var merged = 0;
  for (final (:app, :id, :entry) in [...found, ...spool.claim()]) {
    final isNew = state.merge(
      app,
      id,
      entry,
      repoOf: (app) => repos[app] ??= repoSlug(paths.sources, app),
    );
    if (isNew) merged++;
  }
  await state.save(paths.state);
  spool.clear();
  await state.writeReports(paths.reports);
  if (db != null && !keep) {
    final gone = <String, Map<String, Object?>>{};
    for (final (:app, :id, entry: _) in found) {
      (gone[app] ??= {})[id] = null;
    }
    try {
      for (final MapEntry(key: app, value: ids) in gone.entries) {
        await db.patch('$app/errors', ids);
      }
    } on RtdbException catch (error) {
      failure = error.message;
    }
  }
  return (merged: merged, rtdbError: failure);
}
