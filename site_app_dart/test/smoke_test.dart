// The strings are code and bytes, where a blank would count.
// ignore_for_file: missing_whitespace_between_adjacent_strings

/// The browser check with a real headless Chromium.
@TestOn('linux')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/serve.dart';
import 'package:site_app/src/smoke.dart';
import 'package:site_app/src/stage.dart';
import 'package:test/test.dart';

const String _viewport = '<meta name="viewport" content="width=device-width">';

/// Enough colours to count as painted.
final String _stripes = [
  for (var at = 0; at < 12; at++)
    '<div style="height:40px;background:hsl(${at * 30} 90% 50%)"></div>',
].join();

void main() {
  late PythonPath temp;
  late HttpServer server;

  setUp(() async {
    temp = PythonPath(Directory.systemTemp.createTempSync('site-smoke-').path);
    server = await serveApps(temp);
  });
  tearDown(() async {
    await server.close(force: true);
    dropTree(temp);
  });

  void page(String name, String code, {String head = _viewport}) {
    Directory('$temp/$name').createSync();
    File('$temp/$name/index.html').writeAsStringSync(
      '<!doctype html><html><head>$head</head>'
      '<body>$_stripes<script src="a.js"></script></body></html>',
    );
    File('$temp/$name/a.js').writeAsStringSync(code);
  }

  Future<Map<String, Object?>> check(String name, {PythonPath? shots}) =>
      smokeTest(
        'http://127.0.0.1:${server.port}/apps/$name/',
        name,
        shots: shots,
      );

  Future<List<String>> problems(String name) async => [
    for (final view in (await check(name)).values)
      ...((view! as Map)['problems']! as List).cast<String>(),
  ];

  test('the sandbox keeps the storage of a page in its own corner', () async {
    page('boxed', "localStorage.setItem('k', 'v');");
    page('loose', "localStorage.setItem('k', 'v');");
    inject(
      Place({
        ...Platform.environment,
        'SITE_APP_UTILS': Directory.current.parent.path,
      }),
      temp / 'boxed',
      'boxed',
    );
    final verdict = await check('boxed', shots: temp / 'shots');
    expect(passed(verdict), isTrue, reason: '$verdict');
    expect(verdict.keys, ['desktop', 'phone']);
    final card = File('$temp/shots/boxed-card.webp').readAsBytesSync();
    expect(String.fromCharCodes(card.sublist(8, 12)), 'WEBP');
    for (final view in verdict.keys) {
      expect(File('$temp/shots/boxed-$view.png').existsSync(), isTrue);
    }
    expect(await problems('loose'), [
      "storage outside app:loose:: ['k']",
      "storage outside app:loose:: ['k']",
    ]);
  });

  test('what is broken is named', () async {
    page(
      'broken',
      "console.error('hm'); new Image().src = 'gone.png';"
          "document.body.style.width = '3000px';"
          "setTimeout(() => { throw new Error('bang'); });",
      head: '',
    );
    final found = (await problems('broken')).toSet();
    expect(
      found,
      containsAll(<Matcher>[
        contains('console error: hm'),
        startsWith('HTTP 404: http://127.0.0.1'),
        contains('uncaught: Error: bang'),
        contains('no viewport meta tag'),
        matches(r'^page is \d+px wider than the screen$'),
      ]),
    );
  });
}
