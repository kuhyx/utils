import 'dart:io';

import 'package:flutter_web_drive/src/errors.dart';
import 'package:python_compat/python_compat.dart';

/// The real program: /usr/local/bin/chromium is a wrapper that writes hosts.
const String chromiumPath = '/usr/bin/chromium';

/// Runs a short command without output and returns its exit code. It is found
/// by the `PATH` of this process: game-research puts its own `systemd-run`
/// first there.
Future<int> runQuietly(List<String> command) async {
  try {
    final result = await Process.run(
      command.first,
      command.sublist(1),
      stdoutEncoding: null,
      stderrEncoding: null,
    );
    return result.exitCode;
  } on ProcessException catch (error) {
    throw DriveError(
      'start',
      'cannot run ${command.first}: ${error.message}',
      exitBrowser,
    );
  }
}

/// `1400x1000` as a width and a height.
(int, int) parseSize(String size) {
  final match = RegExp(r'^([0-9]+)x([0-9]+)$').firstMatch(size);
  final width = int.tryParse(match?[1] ?? '');
  final height = int.tryParse(match?[2] ?? '');
  if (width == null || height == null) {
    throw DriveError(
      'start',
      '--size must look like 1400x1000, got ${pythonReprOf(size)}',
      exitUsage,
    );
  }
  return (width, height);
}

/// A headless Chromium with its port on loopback and a profile that stays.
///
/// Without extensions: the Claude one of `chromium-flags.conf` would sit in
/// this session. With the basic password store it never asks the keyring of
/// the desktop, which could open a window on the screen.
List<String> chromiumCommand({
  required String url,
  required String profile,
  required int cdpPort,
  required (int, int) size,
}) => [
  chromiumPath,
  '--headless=new',
  '--remote-debugging-port=$cdpPort',
  '--remote-debugging-address=127.0.0.1',
  '--user-data-dir=$profile',
  '--disable-extensions',
  '--no-first-run',
  '--no-default-browser-check',
  '--password-store=basic',
  '--mute-audio',
  '--hide-scrollbars',
  '--enable-unsafe-swiftshader',
  '--window-size=${size.$1},${size.$2}',
  url,
];

/// [command] as a unit of the user, so that the browser outlives the shell.
///
/// The unit knows no display: even with a wrong flag there is no screen on
/// which the browser could open a window.
List<String> unitCommand(String unit, List<String> command) => [
  'systemd-run',
  '--user',
  '--unit=$unit',
  '--collect',
  '--quiet',
  '-p',
  'UnsetEnvironment=DISPLAY WAYLAND_DISPLAY',
  ...command,
];
