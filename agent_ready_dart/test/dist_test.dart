// HTML and robots.txt cut over lines: a space at a cut would change them.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:convert';
import 'dart:io';

import 'package:agent_ready/agent_ready.dart';
import 'package:agent_ready/src/site.dart';
import 'package:test/test.dart';

import 'sites.dart';

final RegExp _line = RegExp(r'^(PASS|FAIL|SKIP) AR-(FIND|READ|ACT)-\d\d \S');

void main() {
  late Directory root;
  late Map<String, String> site;
  setUp(() {
    root = Directory.systemTemp.createTempSync('agent_ready');
    site = goodSite();
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<(int, List<String>)> run([List<String> flags = const []]) async {
    writeSite(root, site);
    final out = StringBuffer();
    final code = await runAgentReady(['dist', root.path, ...flags], out: out);
    final lines = const LineSplitter().convert('$out');
    expect(lines, everyElement(matches(_line)));
    return (code, lines);
  }

  /// Runs the check; there must be a line with [start] that has [text] in it.
  Future<void> expectLine(
    String start,
    String text, [
    List<String> flags = const [],
  ]) async {
    final (code, lines) = await run(flags);
    expect(lines, contains(allOf(startsWith(start), contains(text))));
    if (start.startsWith('FAIL')) expect(code, 1);
  }

  void edit(String name, String from, String to) {
    expect(site[name], contains(from));
    site[name] = site[name]!.replaceFirst(from, to);
  }

  test('a good build passes', () async {
    final (code, lines) = await run();
    expect(lines.where((line) => line.startsWith('FAIL')), isEmpty);
    expect(code, 0);
    for (final id in ['FIND-01', 'FIND-03', 'FIND-04', 'READ-01', 'READ-02']) {
      expect(lines, contains(startsWith('PASS AR-$id ')));
    }
    expect(lines, contains(startsWith('SKIP AR-ACT-10 act stage off')));
  });

  test('a bare JavaScript app fails every item', () async {
    site = {
      'index.html': '<!doctype html><body><div id="root"></div></body>',
      'robots.txt':
          'User-agent: *\nDisallow:\n\nUser-agent: GPTBot\nDisallow: /',
    };
    final (code, lines) = await run();
    expect(code, 1);
    for (final id in [
      ...['FIND-01', 'FIND-03', 'FIND-04', 'READ-01', 'READ-02', 'READ-03'],
      ...['READ-06', 'READ-07', 'READ-08', 'READ-09'],
    ]) {
      expect(lines, contains(startsWith('FAIL AR-$id ')));
    }
    expect(lines, contains(contains('gptbot')));
  });

  test('robots.txt without a group for all agents', () async {
    edit('robots.txt', 'User-agent: *', 'User-agent: Foo');
    await expectLine('FAIL AR-FIND-01', "no 'User-agent: *' group");
  });

  test('a sitemap that robots.txt does not name is still read', () async {
    site['robots.txt'] = 'User-agent: *\nDisallow:\n';
    await expectLine('FAIL AR-FIND-03', "no 'Sitemap:' line");
    await expectLine('PASS AR-READ-01', '2 pages');
  });

  test('a sitemap index leads to its children', () async {
    site['pages.xml'] = site['sitemap.xml']!;
    site['sitemap.xml'] =
        '<sitemapindex><sitemap><loc>$origin/pages.xml</loc></sitemap>'
        '</sitemapindex>';
    await expectLine('PASS AR-FIND-03', 'lists 2 pages');
  });

  test('a sitemap of another site, and an empty one', () async {
    site['sitemap.xml'] =
        '<urlset><url><loc>https://other.test/x/</loc></url></urlset>';
    await expectLine('FAIL AR-FIND-03', '1 <loc> URLs are not on');
    site['sitemap.xml'] = '<urlset/>';
    await expectLine('FAIL AR-FIND-03', 'no <loc> entries');
    await expectLine('FAIL AR-READ-01', 'sitemap yielded no pages');
  });

  test('pages that are gone, or copies of the homepage', () async {
    site['dup/index.html'] = site['index.html']!;
    edit(
      'sitemap.xml',
      '</urlset>',
      '<url><loc>$origin/dup/</loc></url><url><loc>$origin/gone/</loc></url>'
          '</urlset>',
    );
    await expectLine('FAIL AR-READ-01', '/gone/ (HTTP 404)');
    await expectLine(
      'FAIL AR-READ-01',
      '/dup/ (byte-identical to the homepage shell)',
    );
  });

  test('--max-pages is for live sites: a build is checked whole', () async {
    final urls = [for (var i = 0; i < 6; i++) '/p$i/'];
    for (final url in urls) {
      site['${url.substring(1)}index.html'] = page(url, '/index.md');
    }
    site['p5/index.html'] = '<body></body>';
    edit(
      'sitemap.xml',
      '</urlset>',
      '${[for (final url in urls) '<loc>$origin$url</loc>'].join()}</urlset>',
    );
    await expectLine('FAIL AR-READ-01', '/p5/', ['--max-pages', '3']);
  });

  test('code without a language, in HTML and in markdown', () async {
    edit('about/index.html', ' class="language-python"', '');
    await expectLine('FAIL AR-READ-05', '/about/ (1 untagged <pre><code>)');
    edit('about/index.md', '```python', '```');
    await expectLine('FAIL AR-READ-05', '/about/index.md (1 untagged fences)');
  });

  test('llms.txt with a broken link', () async {
    site['llms.txt'] = '${site['llms.txt']}- [Gone](/gone/): missing\n';
    await expectLine('FAIL AR-READ-07', 'broken links: /gone/');
  });

  test('a homepage with bad JSON-LD', () async {
    edit('index.html', '"@context"', '@context');
    await expectLine('FAIL AR-READ-08', '1 JSON-LD blocks fail');
  });

  test('a catalog that holds null is no catalog', () async {
    site['.well-known/ai-catalog.json'] = 'null';
    await expectLine('FAIL AR-FIND-04', 'top level must be a JSON object');
  });

  test('WebMCP in a script of the site', () async {
    edit(
      'index.html',
      '</body>',
      '<script src="https://cdn.test/x.js"></script>'
          '<script src="/app.js"></script></body>',
    );
    site['app.js'] = 'document.modelContext.registerTool({});';
    await expectLine('PASS AR-ACT-07', '', ['--act']);
  });

  test('OpenAPI: every operation has an id', () async {
    for (final (paths, start, text) in [
      (
        {
          '/p': {
            'get': {'operationId': 'x'},
          },
        },
        'PASS',
        '1 operations',
      ),
      (
        {
          '/p': {'get': <String, Object>{}},
        },
        'FAIL',
        'lack operationId',
      ),
      (<String, Object>{}, 'FAIL', 'no operations in paths'),
      (5, 'FAIL', 'no operations in paths'),
      (
        {
          '/a': 'x',
          '/b': {'parameters': <Object>[], 'get': 1},
        },
        'FAIL',
        '1 operations lack',
      ),
    ]) {
      site['openapi.json'] = jsonEncode({'openapi': '3.1.0', 'paths': paths});
      await expectLine('$start AR-ACT-02', text, ['--act']);
    }
  });

  test('a build folder never serves a file from outside of it', () async {
    File('${root.path}/secret.txt').writeAsStringSync('no');
    final dist = Directory('${root.path}/dist')..createSync();
    final site = DirSite(dist.path);
    expect(site.fileFor('/../secret.txt'), isNull);
    expect(site.fileFor('/%2e%2e/secret.txt'), isNull);
    expect((await site.get('/../secret.txt')).status, 404);
  });

  test('links that leave the site have no path on it', () {
    final site = DirSite(root.path);
    expect(site.toPath('https://other.test/x'), isNull);
    expect(site.toPath('mailto:a@b.test'), isNull);
    expect(site.toPath('/rel/'), '/rel/');
    expect(site.toPath('https://dist.invalid'), '/');
  });

  test('bad usage is exit 2, help is exit 0', () async {
    for (final args in [
      <String>[],
      ['dist'],
      ['dist', '${root.path}/missing'],
      ['url', 'not-a-url'],
      ['dist', root.path, '--what'],
      ['dist', root.path, '--min-text'],
      ['dist', root.path, '--min-text', 'x'],
      ['dist', root.path, '--budget', '3'],
    ]) {
      final err = StringBuffer();
      expect(await runAgentReady(args, err: err), 2, reason: '$args');
      expect('$err', startsWith('agent_ready: '), reason: '$args');
    }
    final out = StringBuffer();
    expect(await runAgentReady(['--help'], out: out), 0);
    expect('$out', contains('Usage:'));
  });
}
