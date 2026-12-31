/// The worker's heartbeat at `presence/workers/{worker}`.
///
/// Clients judge the worker alive from when beats stop arriving (`beat` is a
/// server timestamp, kept clear beside the sealed unit), never by comparing
/// it to their own clock.
library;

import 'dart:io';

import 'package:rtdb_relay_dart/src/rtdb_client.dart';
import 'package:rtdb_relay_dart/src/rtdb_stream.dart' show Sleep;

/// The time between two beats.
const Duration kBeat = Duration(seconds: 30);

/// One beat: server time, the host and the worker's build.
Map<String, Object?> beatNode(String version) => {
  'beat': kServerTime,
  'host': Platform.localHostname,
  'version': version,
};

/// Writes a beat every [kBeat] until [until] completes or a write fails.
Future<void> beatForever(
  RtdbClient db,
  String worker,
  String version, {
  Sleep? sleep,
  Future<void>? until,
}) async {
  final wait = sleep ?? Future<void>.delayed;
  var stopped = false;
  final stop = until?.then((_) => stopped = true);
  while (!stopped) {
    await db.put(
      '${db.layout.root}/presence/workers/$worker',
      beatNode(version),
    );
    await Future.any([wait(kBeat), ?stop]);
  }
}
