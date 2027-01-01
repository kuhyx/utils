/// install.sh and verify-stage1.sh with an /etc and a /usr/local of their own.
@TestOn('linux')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Directory folder;
  late String exe;
  setUpAll(() async {
    folder = Directory.systemTemp.createTempSync('guard-lib-install');
    exe = await compile(folder);
  });
  tearDownAll(() => folder.deleteSync(recursive: true));

  Future<String> inSandbox(
    String script, {
    String? dart,
    Map<String, String> environment = const {},
  }) async {
    final home = folder.createTempSync('world').path;
    final world = World(home);
    Link(
      '$home/fakes/runuser',
    ).createSync('$utils/guard_lib_dart/test/fakes/tool.sh');
    // The sandbox has its own of these.
    Link('$home/fakes/sleep').deleteSync();
    final done = await Process.run(
      'unshare',
      [
        ...['-rm', '$utils/guard_lib_dart/test/fakes/sandbox.sh'],
        ...['bash', '-c', script, 'bash', '$utils/guard-lib'],
      ],
      includeParentEnvironment: false,
      environment: {
        'PATH': '${world.home}/fakes:/usr/bin:/bin',
        'HOME': home,
        'LC_ALL': 'C',
        'WORLD': home,
        'FAIL': '',
        'GUARD_LIB_LOG': '$home/guard-lib.log',
        'EXE': dart ?? '',
        ...environment,
      },
    );
    return '${done.stdout}${done.stderr}'
        .replaceAll(home, '@')
        .replaceAll(RegExp('(until|expired at) [A-Z].*'), '<date>')
        .replaceAll(RegExp(r'/tmp/[\w./-]+'), '<temp>');
  }

  final skip = File('/usr/bin/dart').existsSync() ? null : 'no /usr/bin/dart';

  test('install.sh puts the Dart program next to the shell files', () async {
    final said = await inSandbox(
      r'"$1/install.sh" && guardctl --help | head -1 && '
      'rm /usr/local/lib/guard-lib/*.sh && guardctl --help | tail -1',
      dart: exe,
    );
    expect(said, contains('code 0'));
    expect(said, contains('usr/local/lib/guard-lib/guardctl-dart'));
    // It answers without the shell files, so it is the one that ran.
    expect(said, contains('package-block end <name>'));
  }, skip: skip);

  test('install.sh takes an old Dart program away', () async {
    for (final (dart, second) in [
      (null, r'"$1/install.sh"'),
      (exe, r'UTILS_GATE=python "$1/install.sh"'),
    ]) {
      final said = await inSandbox(
        'mkdir -p /usr/local/lib/guard-lib; '
        'echo old >/usr/local/lib/guard-lib/guardctl-dart; '
        '$second && guardctl --help | head -1',
        dart: dart,
      );
      expect(said, contains('code 0'));
      expect(said, contains('Usage: guardctl'));
      expect(said, contains('usr/local/lib/guard-lib/common.sh'));
      expect(said, isNot(contains('lib/guard-lib/guardctl-dart')));
      expect(said.contains('no dart today'), dart == null);
    }
  }, skip: skip);

  test('verify-stage1.sh finds the same in both', () async {
    // Installed once before: the launcher looks for the Dart program.
    const script = r'"$1/install.sh" >/dev/null 2>&1; "$1/verify-stage1.sh"';
    for (final more in [
      <String, String>{},
      {'NO_WATCHER': '1'},
      {'FAIL': '^systemctl daemon'},
      {'FAIL': r'^chattr \+i'},
    ]) {
      final shell = await inSandbox(
        script,
        dart: exe,
        environment: {...more, 'UTILS_GATE': 'python'},
      );
      final dart = await inSandbox(script, dart: exe, environment: more);
      String same(String said) => said
          .replaceAll('Compiling the Dart guardctl ...\n', '')
          .replaceAll(RegExp(r'.*guardctl-dart\n'), '');
      expect(same(dart), same(shell), reason: '$more');
      if (more.isEmpty) expect(dart, contains('15 passed, 0 failed'));
    }
  }, skip: skip);
}
