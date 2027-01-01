import 'dart:async';
import 'dart:io';

import 'package:chromium/src/session.dart';

/// The flags of every browser of this library. Without extensions: those of
/// `chromium-flags.conf` would sit in the page. With the basic password store
/// it never asks the keyring of the desktop, which could open a window.
const List<String> headlessFlags = [
  '--headless=new',
  '--disable-extensions',
  '--disable-background-networking',
  '--disable-background-timer-throttling',
  '--disable-backgrounding-occluded-windows',
  '--disable-renderer-backgrounding',
  '--force-color-profile=srgb',
  '--hide-scrollbars',
  '--mute-audio',
  '--no-default-browser-check',
  '--no-first-run',
  '--password-store=basic',
];

/// A headless Chromium of our own, with a profile that goes when it stops.
class Chromium {
  Chromium._(this._process, this._profile, this._port, this._browser);

  /// Starts [executable] with [flags] on top of [headlessFlags].
  ///
  /// It gets no display: with one named in its environment, a headless
  /// Chromium leaves the canvas of a Godot game black.
  static Future<Chromium> start({
    String executable = '/usr/bin/chromium',
    List<String> flags = const [],
    Duration patience = const Duration(seconds: 60),
  }) async {
    final profile = Directory.systemTemp.createTempSync('chromium-');
    final environment = {...Platform.environment}
      ..remove('DISPLAY')
      ..remove('WAYLAND_DISPLAY');
    Process? process;
    try {
      final started = process = await Process.start(
        executable,
        [
          ...headlessFlags,
          '--remote-debugging-port=0',
          '--user-data-dir=${profile.path}',
          ...flags,
          'about:blank',
        ],
        environment: environment,
        includeParentEnvironment: false,
      );
      unawaited(started.stdin.close());
      unawaited(started.stdout.drain<void>());
      unawaited(started.stderr.drain<void>());
      final (port, path) = await _address(profile, started, patience);
      final browser = await CdpSession.connect('ws://127.0.0.1:$port$path');
      return Chromium._(started, profile, port, browser);
    } on Object {
      if (process != null) await _kill(process, profile);
      await _drop(profile);
      rethrow;
    }
  }

  final Process _process;
  final Directory _profile;
  final int _port;
  final CdpSession _browser;

  /// Where the browser listens; it writes that into its profile. Its stderr
  /// says so too, but a wrapper around the browser may keep that.
  static Future<(int, String)> _address(
    Directory profile,
    Process process,
    Duration patience,
  ) async {
    int? ended;
    unawaited(process.exitCode.then((code) => ended = code));
    final file = File('${profile.path}/DevToolsActivePort');
    final clock = Stopwatch()..start();
    while (clock.elapsed < patience) {
      if (ended != null) throw CdpError('the browser ended with $ended');
      if (file.existsSync()) {
        final lines = file.readAsLinesSync();
        final port = lines.isEmpty ? null : int.tryParse(lines.first);
        if (port != null && lines.length > 1) return (port, lines[1]);
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    throw CdpError('the browser did not start in ${patience.inSeconds}s');
  }

  /// Opens an empty page and talks to it. One in the [background] leaves the
  /// page that is shown where it is, so that one goes on drawing.
  Future<CdpSession> newPage({bool background = false}) async {
    final made = await _browser.call('Target.createTarget', {
      'url': 'about:blank',
      'background': background,
    });
    return await CdpSession.connect(
      'ws://127.0.0.1:$_port/devtools/page/${made['targetId']}',
    );
  }

  /// Ends the browser and deletes its profile.
  Future<void> stop() async {
    try {
      await _browser.call(
        'Browser.close',
        const {},
        const Duration(seconds: 5),
      );
    } on CdpError {
      // It may be gone before it answers.
    }
    await _browser.close();
    await _kill(_process, _profile);
    await _drop(_profile);
  }

  /// Waits for the end of [process], and forces it if need be. It can be a
  /// wrapper: the browser itself is found by its [profile].
  static Future<void> _kill(Process process, Directory profile) async {
    const wait = Duration(seconds: 5);
    final ended = process.exitCode;
    Future<bool> inTime() =>
        ended.then((_) => true).timeout(wait, onTimeout: () => false);
    if (await inTime()) return;
    process.kill();
    if (await inTime()) return;
    await Process.run('/usr/bin/pkill', ['-KILL', '-f', '--', profile.path]);
    process.kill(ProcessSignal.sigkill);
    await ended;
  }

  /// A helper process may still write for a moment.
  static Future<void> _drop(Directory profile) async {
    for (var tries = 20; tries > 0 && profile.existsSync(); tries--) {
      try {
        profile.deleteSync(recursive: true);
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }
}
