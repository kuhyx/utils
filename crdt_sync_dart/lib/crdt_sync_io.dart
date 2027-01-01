/// What needs a filesystem: persistence for `LogStore`, and the config,
/// credentials, device id and HTTP client of a headless program.
///
/// Import this instead of (in addition to) `package:crdt_sync/crdt_sync.dart`
/// on platforms with a filesystem (mobile, desktop, server). It pulls in
/// `dart:io`, so it is unavailable on web; the main barrel stays pure Dart.
library;

export 'src/io_device.dart';
export 'src/io_e2e_state.dart';
export 'src/io_firebase.dart';
export 'src/io_http.dart';
export 'src/io_log.dart';
export 'src/io_private_file.dart' show writePrivateFile;
export 'src/io_store.dart';
