/// Drives a Flutter web app in a headless Chromium: as a command, as an MCP
/// server, or from Dart with [Driver].
library;

import 'package:flutter_web_drive/src/driver.dart';

export 'src/cli.dart' show runFlutterWebDrive;
export 'src/driver.dart' show Driver, maxWait;
export 'src/errors.dart';
export 'src/mcp.dart' show serveMcp;
