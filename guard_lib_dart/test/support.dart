/// A made-up system for guardctl: fake tools, and root only by name.
library;

import 'dart:convert';
import 'dart:io';

/// The repo.
final String utils = Directory.current.parent.path;

/// Compiles guardctl into [folder] and gives its path.
Future<String> compile(Directory folder) async {
  final exe = '${folder.path}/guardctl-dart';
  for (;;) {
    final done = await Process.run('dart', [
      ...['compile', 'exe', 'bin/guardctl.dart', '-o', exe],
    ]);
    if (done.exitCode == 0 && File(exe).existsSync()) return exe;
    // The build lock of this PC lets one compile in at a time.
    final words = '${done.stdout}${done.stderr}';
    if (!words.contains('buildlock: queued')) throw StateError(words);
  }
}

const List<String> _tools = [
  ...['cp', 'chattr', 'lsattr', 'mountpoint', 'mount', 'umount'],
  ...['systemctl', 'whoami', 'sleep'],
];

/// What one call did. Times and the folder of the world are taken out.
typedef Done = ({int code, String out, String err, String calls});

/// One made-up system that runs the shell guardctl or the Dart one.
class World {
  /// A new world in [home]. With [exe] the launcher runs that Dart program.
  World(this.home, {this.exe}) {
    for (final folder in ['bin/lib', 'fakes', 'state', 'systemd', 'etc']) {
      Directory('$home/$folder').createSync(recursive: true);
    }
    for (final tool in _tools) {
      Link('$home/fakes/$tool').createSync('$utils/guard_lib_dart/$_fake');
    }
    _copy('guardctl', 'bin/guardctl');
    for (final part in [
      'common',
      'file_guard',
      'file_guard_unlock',
      'package_block',
    ]) {
      _copy('lib/$part.sh', 'bin/lib/$part.sh');
    }
    for (final unit in [
      'guard-file@.path',
      'guard-file@.service',
      'guard-bind-mount@.service',
    ]) {
      _copy('systemd/$unit', 'systemd/$unit');
    }
    final exe = this.exe;
    if (exe != null) Link('$home/bin/lib/guardctl-dart').createSync(exe);
  }

  static const String _fake = 'test/fakes/tool.sh';

  /// Its folder.
  final String home;

  /// The Dart guardctl, null for the shell one.
  final String? exe;

  void _copy(String from, String to) =>
      File('$utils/guard-lib/$from').copySync('$home/$to');

  /// A file of this world.
  File file(String path) => File('$home/$path');

  /// Writes [text] to the file at [path] of this world.
  void write(String path, String text) => file(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text.replaceAll('@', home));

  /// Runs guardctl with [args]; `@` in them is the folder of this world.
  Future<Done> run(
    List<String> args, {
    bool root = true,
    String input = '',
    Map<String, String> environment = const {},
  }) async {
    final process = await Process.start(
      root ? 'unshare' : 'env',
      [
        if (root) '-r',
        '$home/bin/guardctl',
        for (final arg in args) arg.replaceAll('@', home),
      ],
      workingDirectory: home,
      includeParentEnvironment: false,
      environment: {
        'PATH': '$home/fakes:/usr/bin:/bin',
        'HOME': home,
        'LC_ALL': 'C',
        'TZ': 'Europe/Warsaw',
        'WORLD': home,
        'FAIL': '',
        'UTILS_GATE': exe == null ? 'python' : 'dart',
        'GUARD_LIB_CONF_DIR': '$home/etc',
        'GUARD_LIB_LOG': '$home/log/guard-lib.log',
        'GUARD_LIB_SYSTEMD_DIR': '$home/systemd',
        'GUARD_LIB_PACMAN_HOOKS_DIR': '$home/hooks',
        for (final MapEntry(:key, :value) in environment.entries)
          key: value.replaceAll('@', home),
      },
    );
    final out = process.stdout.transform(utf8.decoder).join();
    final err = process.stderr.transform(utf8.decoder).join();
    process.stdin.write(input);
    // It may be gone before it reads a word.
    await process.stdin.close().catchError((_) {});
    final calls = file('state/calls');
    final code = await process.exitCode;
    final done = (
      code: code,
      out: _plain(await out),
      err: _plain(await err),
      calls: calls.existsSync() ? _plain(calls.readAsStringSync()) : '',
    );
    if (calls.existsSync()) calls.deleteSync();
    return done;
  }

  /// Every file that guardctl may have changed: its mode and its content.
  Map<String, String> files() => {
    for (final entry in Directory(home).listSync(recursive: true))
      if (entry is File && !entry.path.startsWith(RegExp('$home/(bin|fakes)/')))
        entry.path.substring(home.length + 1):
            '${entry.statSync().modeString()} '
            '${_plain(entry.readAsStringSync())}',
  };

  String _plain(String text) => text
      .replaceAll(home, '@')
      .replaceAll(
        RegExp(r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[+-]\d\d:\d\d'),
        '<time>',
      )
      .replaceAll(
        RegExp(r'[A-Z][a-z]{2} [A-Z][a-z]{2} [ \d]\d [\d:]{8} [A-Z]+ \d{4}'),
        '<date>',
      )
      .replaceAll(RegExp(r'\b1[789]\d{8}\b'), '<second>');
}
