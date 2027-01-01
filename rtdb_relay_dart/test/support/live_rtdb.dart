/// The shared fake database with the layout and the key of the test vectors.
library;

import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:rtdb_relay_dart/rtdb_relay_testing.dart';

import 'e2e_fixture.dart';
import 'tutor_layout.dart';

export 'package:rtdb_relay_dart/rtdb_relay_testing.dart';

/// Clients of the tests.
extension TutorClient on LiveRtdb {
  /// A client that seals, or that is still locked.
  RtdbClient tutorClient({bool sealed = true}) =>
      client(tutorLayout, sealer: sealed ? vectorSealer() : null);
}
