// A real headless Chromium: a page that holds AAA is clean, and every check
// finds its own fault.
import 'dart:io';

import 'package:test/test.dart';
import 'package:wcag/wcag.dart';

void main() {
  late Directory site;
  late FolderServer server;
  late Map<String, List<Finding>> results;

  setUpAll(() async {
    site = Directory.systemTemp.createTempSync('wcag-test-');
    for (final name in ['good.html', 'bad.html', 'layer.html']) {
      File('test/fixtures/$name').copySync('${site.path}/$name');
    }
    File('../web_ui/dist/ui.css').copySync('${site.path}/ui.css');
    server = await FolderServer.start(site);
    results = await auditPages([
      for (final page in pagesIn(site))
        // An address like that of an app with its own pages behind the `#`.
        page.contains('layer')
            ? '${server.url}$page#/open'
            : '${server.url}$page',
    ], scripts: Directory('page'));
  });

  tearDownAll(() async {
    await server.stop();
    site.deleteSync(recursive: true);
  });

  Set<String> rules(String page) => {
    for (final MapEntry(:key, :value) in results.entries)
      if (key.contains(page)) ...value.map((one) => one.rule),
  };

  test('a page on the shared components is clean in every view', () {
    final good = results.entries.where((one) => one.key.contains('good'));
    expect(good, hasLength(views.length));
    expect(good.expand((one) => one.value), isEmpty);
  });

  test('a page under a dialog, and a control seen only with the focus', () {
    final layer = results.entries.where((one) => one.key.contains('layer'));
    expect(layer, hasLength(views.length));
    expect(layer.expand((one) => one.value), isEmpty);
  });

  for (final rule in [
    'color-contrast-enhanced',
    'target',
    'focus',
    'edge',
    'reflow',
    'spacing',
    'prose',
  ]) {
    test('finds $rule', () => expect(rules('bad'), contains(rule)));
  }

  test('the gate says no for a bad folder and yes for a good page', () async {
    final said = StringBuffer();
    Future<int> gate(String page) => runWcagGate(
      ['--dist', site.path, '--pages', page],
      out: said,
      err: said,
      scripts: Directory('page'),
    );
    expect(await gate('/good.html'), 0);
    expect(await gate('/bad.html'), 1);
    expect('$said', contains('44x44 is the least'));
  });

  test('a Flutter app is left out before its build, a page is not', () async {
    final repo = Directory.systemTemp.createTempSync('wcag-repo-');
    addTearDown(() => repo.deleteSync(recursive: true));
    Future<(int, String)> gate(String script) async {
      File(
        '${repo.path}/repo-contract.toml',
      ).writeAsStringSync('[wcag]\nbuild = "bash b.sh"\ndist = "out"\n');
      File('${repo.path}/b.sh').writeAsStringSync(script);
      final said = StringBuffer();
      final code = await runWcagGate(
        ['--repo', repo.path],
        out: said,
        err: said,
        scripts: Directory('page'),
      );
      return (code, '$said');
    }

    final (left, why) = await gate('exit 9\nflutter build web --release\n');
    expect(left, 0);
    expect(why, contains('widget tests'));
    for (final script in [
      'exit 9\nflutter build web\npnpm build\n',
      '# flutter build web\nexit 9\n',
    ]) {
      final (code, said) = await gate(script);
      expect(code, 1);
      expect(said, contains('build failed'));
    }
  });
}
