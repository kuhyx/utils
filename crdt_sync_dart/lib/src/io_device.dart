import 'dart:io';
import 'dart:math';

import 'device.dart';

String _uuid4() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')];
  return [
    hex.sublist(0, 4),
    hex.sublist(4, 6),
    hex.sublist(6, 8),
    hex.sublist(8, 10),
    hex.sublist(10),
  ].map((part) => part.join()).join('-');
}

/// Returns the id kept in [file], and creates it on the first call.
///
/// [legacyId] is the role name this device pushed under before it had an id
/// of its own; see [DeviceIdentity.legacyId].
///
/// An error while writing is thrown on purpose: an id that is not kept would
/// be a new one on every start, and each leaves a dead device folder behind.
Future<DeviceIdentity> loadDeviceIdentity(File file, {String? legacyId}) async {
  String id;
  try {
    id = (await file.readAsString()).trim();
  } on PathNotFoundException {
    id = '';
  }
  if (id.isEmpty) {
    id = _uuid4();
    await file.parent.create(recursive: true);
    await file.writeAsString('$id\n', flush: true);
  }
  return DeviceIdentity(deviceId: id, legacyId: legacyId);
}
