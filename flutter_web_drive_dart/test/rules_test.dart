/// What only this twin does: a clean word where Python has a traceback.
library;

import 'dart:io';

import 'package:flutter_web_drive/flutter_web_drive.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Directory temp;
  late FakeBrowser browser;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('fwd-rules-');
    browser = await FakeBrowser.start()
      ..nodes = [node(1, label: 'Save')];
  });
  tearDown(() async {
    await browser.stop();
    temp.deleteSync(recursive: true);
  });

  Driver driver({int? port}) => Driver(
    'app',
    cdpPort: port,
    root: PythonPath(temp.path),
    bootPatience: 0.3,
  );

  Matcher fails(int code, String words) => throwsA(
    isA<DriveError>()
        .having((error) => error.code, 'code', code)
        .having((error) => '$error', 'words', contains(words)),
  );

  test('a broken state file is named', () async {
    final file = File('${temp.path}/app/state.json')
      ..parent.createSync()
      ..writeAsStringSync('{');
    await expectLater(
      driver().tree(),
      fails(exitBrowser, '${file.path} is not a state file'),
    );
    file.writeAsStringSync('{"unit": "u"}');
    await expectLater(driver().stop(), fails(exitBrowser, 'delete it'));
  });

  test('a browser that goes away in a verb is exit 3', () async {
    browser.lostAt = 'Runtime.evaluate';
    await expectLater(
      driver(port: browser.port).tree(),
      fails(exitBrowser, 'Runtime.evaluate'),
    );
  });

  test('an answer that is not JSON is not our browser', () async {
    browser.version = 'hello';
    await expectLater(
      driver(port: browser.port).tree(),
      fails(exitUnsafe, 'not headless (?)'),
    );
  });

  test('a picture that cannot be written is said', () async {
    File('${temp.path}/file').writeAsStringSync('');
    await expectLater(
      driver(port: browser.port).shot(out: '${temp.path}/file/a.png'),
      fails(exitFail, 'cannot write'),
    );
  });

  test('a number without an end is a bad argument', () async {
    for (final word in ['nan', 'inf', '-inf']) {
      final err = StringBuffer();
      final code = await runFlutterWebDrive(
        ['wait', 'x', '--timeout=$word'],
        out: StringBuffer(),
        err: err,
        environment: {'FWD_ARTEFACTS': temp.path},
      );
      expect(code, exitUsage);
      expect('$err', contains("invalid float value: '$word'"));
    }
  });

  test('the help names every verb', () async {
    final out = StringBuffer();
    final code = await runFlutterWebDrive(
      ['tap', '-h'],
      out: out,
      err: StringBuffer(),
      environment: const {},
    );
    expect(code, 0);
    expect('$out', allOf(contains('tap-xy X Y'), contains('mcp ')));
  });
}
