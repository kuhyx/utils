// HTML and robots.txt cut over lines: a space at a cut would change them.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:convert';

import 'package:agent_ready/src/context.dart';
import 'package:agent_ready/src/formats.dart';
import 'package:agent_ready/src/report.dart';
import 'package:agent_ready/src/scan.dart';
import 'package:agent_ready/src/site.dart';
import 'package:agent_ready/src/url.dart';
import 'package:test/test.dart';

import 'sites.dart';

// From the spec, "llms.txt shape (informative)".
const String _llms = '''
# Acme
> Acme ships a payments API for developers.

## Docs
- [Quickstart](https://example.com/docs/quickstart): first charge in one request

## API
- [OpenAPI](https://example.com/openapi.json): full request and response contract
''';

Map<String, Object?> _catalog(Object? entry) => {
  'specVersion': '1.0',
  'entries': [entry],
};

List<String> _blocked(String robots) => [
  for (final group in parseRobots(robots))
    if (group.blocksAll) ...group.agents,
];

void main() {
  test('llms.txt: the shape of the spec, with prose and bullets', () {
    expect(llmsProblems(_llms), isEmpty);
    expect(llmsLinks(_llms).first, 'https://example.com/docs/quickstart');
    final prose = _llms.replaceFirst('## API', 'v2\n\n## Notes\n- x\n\n## API');
    expect(llmsProblems(prose), isEmpty);
    for (final (text, problem) in [
      (_llms.replaceFirst('# Acme\n', ''), 'H1'),
      (_llms.replaceFirst(RegExp('> .*\n'), ''), 'blockquote'),
      ('# Acme\n> summary\n\nno sections\n', 'link list'),
      ('<!doctype html><html></html>', 'HTML'),
    ]) {
      expect(llmsProblems(text).join(), contains(problem));
    }
  });

  test('AI Catalog: what each entry must have', () {
    const good = {'identifier': 'a', 'type': 't', 'data': <String, Object>{}};
    expect(catalogProblems(_catalog(good)), isEmpty);
    for (final (catalog, problem) in [
      (<Object>[], 'object'),
      ({'entries': <Object>[]}, 'specVersion'),
      ({'specVersion': '1', 'entries': <Object>[]}, 'Major.Minor'),
      ({'specVersion': '1.0'}, 'entries'),
      (_catalog({...good, 'identifier': null}), 'identifier'),
      (_catalog({...good, 'type': 1}), 'type'),
      (_catalog({...good, 'url': 'u'}), 'exactly one'),
      ({..._catalog(good), 'host': <String, Object>{}}, 'host.displayName'),
      (_catalog('nope'), 'entries[0]: must be an object'),
    ]) {
      expect(catalogProblems(catalog).join(), contains(problem));
    }
    expect(catalogValues(const <Object>[], 'url'), isEmpty);
    expect(catalogValues({'entries': 'x'}, 'type'), isEmpty);
    expect(catalogValues(_catalog(good), 'type'), ['t']);
  });

  test('robots.txt: only a group kept off the whole site is blocked', () {
    expect(
      _blocked(
        'User-agent: *\nDisallow:\n\n'
        'User-Agent: GPTBot\nUser-agent: CCBot\nDisallow: /*\n',
      ),
      ['gptbot', 'ccbot'],
    );
    expect(
      _blocked(
        'User-agent: *\nDisallow: /search/\n\n'
        'User-agent: ClaudeBot\nDisallow: /\nAllow: /\n',
      ),
      isEmpty,
    );
    expect(robotsSitemaps('Sitemap: https://x.test/s.xml\n'), [
      'https://x.test/s.xml',
    ]);
  });

  group('sitemap', () {
    (String, List<String>) parse(String text) =>
        parseSitemap(utf8.encode(text));

    test('its kind and addresses', () {
      final (kind, urls) = parse(goodSite()['sitemap.xml']!);
      expect(kind, 'urlset');
      expect(urls, ['$origin/', '$origin/about/']);
      expect(parse('<urlset><loc> /a?b=1&amp;c </loc></urlset>').$2, [
        '/a?b=1&c',
      ]);
      expect(parse('<urlset><loc><![CDATA[/a]]></loc></urlset>').$2, ['/a']);
    });

    // The XML package itself takes most of these.
    for (final bad in [
      '',
      '<html>not xml',
      '<feed><loc>https://x.test/</loc></feed>',
      ' <?xml version="1.0"?><urlset/>',
      '<?xml version="1.0" encoding=UTF-8?><urlset/>',
      '<urlset/>text',
      '<urlset>a & b</urlset>',
      '<urlset>&nbsp;</urlset>',
      '<urlset>]]></urlset>',
      '<urlset a="<loc/>"/>',
      '<urlset a b="1"/>',
      '<urlset a="1" a="2"/>',
      '<urlset><x:loc>a</x:loc></urlset>',
      '<urlset>\x01</urlset>',
    ]) {
      test('refuses ${jsonEncode(bad)}', () {
        expect(() => parse(bad), throwsFormatException);
      });
    }
  });

  test('code fences: one in another is no block of its own', () {
    expect(untaggedFences('```python\nx\n```\n'), 0);
    expect(untaggedFences('```\nx\n```\n~~~\ny\n~~~\n'), 2);
    expect(untaggedFences('````md\n```\ninner\n```\n````\n'), 0);
    expect(untaggedFences('```python\n~~~\n```\n```\nz\n```\n'), 1);
  });

  group('a page', () {
    test('with everything', () {
      final scan = PageScan(page('Dice', '/index.md', isHome: true));
      expect(scan.text.length, greaterThan(150));
      expect((scan.codeBlocks, scan.untaggedCode), (1, 0));
      expect(scan.linkHref('alternate', 'text/markdown'), '/index.md');
      expect(scan.linkHref('ai-catalog'), catalog);
      expect(scan.anchors, contains('/about/'));
      expect(scan.goodData, 1);
    });

    test('that needs JavaScript has no text', () {
      final scan = PageScan(
        '<!doctype html><head><title>App</title></head>'
        '<body><div id="root"></div><script src="/app.js"></script></body>',
      );
      expect(scan.text, isEmpty);
      expect(scan.anchors, isEmpty);
      expect(scan.scripts, ['/app.js']);
    });

    test('with bad JSON-LD and code without a language', () {
      final scan = PageScan(
        '<pre><code>x</code></pre>'
        '<script type="application/ld+json">{bad</script>'
        '<script type="application/ld+json">{"name": "x"}</script>'
        '<script type="application/ld+json">[]</script>',
      );
      expect((scan.untaggedCode, scan.goodData, scan.badData), (1, 0, 3));
    });

    test('hides a template, whatever is left open in it', () {
      for (final inside in ['<noscript>x', '<div>x', '<li>x', '<p>x']) {
        final page = '<body><template>$inside</template><p>visible</p></body>';
        expect(PageScan(page).text, 'visible', reason: inside);
      }
    });

    test('has the links of its noscript part, but not its text', () {
      final scan = PageScan('<p>a</p><noscript><a href="/x">b</a></noscript>');
      expect(scan.text, 'a');
      expect(scan.anchors, ['/x']);
    });

    test('counts a <pre> in a <pre> once each', () {
      final scan = PageScan(
        '<pre><pre><code>a</code></pre><code class="lang-x">b</code></pre>',
      );
      expect((scan.codeBlocks, scan.untaggedCode), (2, 1));
    });

    test('is read as a browser does after a stray <head>', () {
      expect(PageScan('<body><p>a</p><head><p>b</p>').text, 'a b');
    });
  });

  test('links are joined as Python does it', () {
    final page = SplitUrl('https://a.test/x/y?q=1');
    for (final (link, origin, path) in [
      ('z', 'https://a.test', '/x/z'),
      ('../../z/', 'https://a.test', '/z/'),
      ('./a/../b/./c', 'https://a.test', '/x/b/c'),
      ('?p=2', 'https://a.test', '/x/y'),
      ('//b.test/c', 'https://b.test', '/c'),
      ('http://b.test', 'http://b.test', ''),
    ]) {
      final to = page.join(link);
      expect((to.origin, to.path), (origin, path), reason: link);
    }
    expect(unquote('a%20b%C3%A9%zz%ff'), 'a bé%zz\ufffd');
  });

  test('Link header: the first with the relation and the type', () {
    final answer = Response(200, 'text/html', const [], const {
      'link':
          'garbage, </no-rel>; type=x, </other>; rel=preload, '
          '</a.md>; rel="alternate"; type="text/plain", '
          '</b.md>; rel="alternate"; type="text/markdown"',
    });
    expect(linkHeaderHref(answer, 'alternate', 'text/markdown'), '/b.md');
    expect(linkHeaderHref(answer, 'alternate'), '/a.md');
    expect(linkHeaderHref(answer, 'ai-catalog'), isNull);
    expect(linkHeaderHref(Response(200, '', const []), 'alternate'), isNull);
  });

  test('a network failure is a SKIP and exit 3, but a FAIL wins', () async {
    final out = StringBuffer();
    final report = Report(out);
    await report.guard(
      'AR-FIND-01',
      () async => throw const Undeterminable('refused'),
    );
    expect('$out', 'SKIP AR-FIND-01 undeterminable (network): refused\n');
    expect(report.exitCode, 3);
    report.fail('AR-FIND-01', 'x');
    expect(report.exitCode, 1);
    expect(summarize(['a', 'b']), 'a, b');
    expect(summarize('abcdef'.split('')), 'a, b, c, d (+2 more)');
  });
}
