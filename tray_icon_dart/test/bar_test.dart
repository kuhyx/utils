import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// How long a step may take. It takes 1 s at most, and 3 s on a full PC. A lost
/// click kept the test, and with it the build slot, for over 60 s.
const Duration _step = .new(seconds: 10);

/// The icon in a real i3bar on a hidden screen, with real clicks.
void main() {
  final missing = [
    for (final tool in ['Xvfb', 'i3', 'i3bar', 'xdotool', 'xwininfo'])
      if (Process.runSync('which', [tool]).exitCode != 0) tool,
  ];

  test('a click, a menu line, a new look and the end', () async {
    final screen = await _screen();
    final asked = await Process.start(Platform.resolvedExecutable, [
      'test/tray_program.dart',
    ], environment: screen);
    addTearDown(asked.kill);
    unawaited(asked.stderr.forEach(stderr.add));
    final said = StreamIterator(
      asked.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    Future<String> next() async {
      final isNext = await said.moveNext().timeout(
        _step,
        onTimeout: () => fail('the program said nothing for $_step'),
      );
      expect(isNext, isTrue, reason: 'the program ended');
      return said.current;
    }

    expect(await next(), 'up');
    final at = await _place(screen, 'tray-test');
    await _mouse(screen, at, 1);
    expect(await next(), 'click');
    await _mouse(screen, at, 3);
    await _run(screen, 'xdotool', ['key', 'Down', 'Down', 'Return']);
    expect(await next(), 'pick second');
    await _mouse(screen, at, 3);
    await _run(screen, 'xdotool', ['key', 'Down', 'Return']);
    expect(await next(), 'pick quit');
    expect(await next(), 'done');
    expect(await asked.exitCode.timeout(_step), 0);
  }, skip: missing.isEmpty ? false : 'not installed: $missing');

  test('without a screen it says so', () async {
    final done = await Process.run(
      Platform.resolvedExecutable,
      ['test/tray_program.dart'],
      environment: {'DISPLAY': '', 'WAYLAND_DISPLAY': ''},
    );
    expect(done.exitCode, isNot(0));
    expect(done.stderr, contains('no screen for the tray icon'));
  });
}

/// A hidden screen with i3 and its bar; gives what a program needs to use it.
Future<Map<String, String>> _screen() async {
  final folder = Directory.systemTemp.createTempSync('tray');
  final x = await Process.start('Xvfb', [
    '-displayfd',
    '1',
    '-screen',
    '0',
    // i3 switches to this size; the pointer could not leave a smaller one.
    '1280x1024x24',
    '-nolisten',
    'tcp',
  ]);
  final number = await x.stdout.transform(utf8.decoder).first;
  final screen = {
    'DISPLAY': ':${number.trim()}',
    'HOME': folder.path,
    'XDG_RUNTIME_DIR': folder.path,
    'WAYLAND_DISPLAY': '',
  };
  final config = File(
    '${folder.path}/config',
  )..writeAsStringSync('font pango:monospace 10\nbar {\n  tray_padding 0\n}\n');
  final i3 = await Process.start('i3', [
    '-c',
    config.path,
  ], environment: screen);
  addTearDown(() async {
    i3.kill();
    await i3.exitCode;
    x.kill();
    await x.exitCode;
    folder.deleteSync(recursive: true);
  });
  return screen;
}

/// The middle of the window [name], once the bar has taken it in.
Future<(int, int)> _place(Map<String, String> screen, String name) async {
  final line = RegExp('"$name".* \\+(\\d+)\\+(\\d+)\$', multiLine: true);
  final clock = Stopwatch()..start();
  while (true) {
    final tree = await _run(screen, 'xwininfo', ['-root', '-tree']);
    final found = line.firstMatch(tree);
    if (found != null) {
      final (x, y) = (int.parse(found[1]!), int.parse(found[2]!));
      if (y > 900) return (x + 5, y + 5);
    }
    if (clock.elapsed > _step) fail('no icon $name in the bar:\n$tree');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Future<void> _mouse(Map<String, String> screen, (int, int) at, int button) =>
    _run(screen, 'xdotool', [
      'mousemove',
      '${at.$1}',
      '${at.$2}',
      'click',
      '$button',
      'sleep',
      '0.3',
    ]);

Future<String> _run(
  Map<String, String> screen,
  String program,
  List<String> arguments,
) async {
  final done = await Process.run(program, arguments, environment: screen);
  expect(done.exitCode, 0, reason: '$program: ${done.stderr}');
  return done.stdout as String;
}
