// HTML and robots.txt cut over lines: a space at a cut would change them.
// ignore_for_file: missing_whitespace_between_adjacent_strings
// ignore_for_file: no_adjacent_strings_in_list

import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// The origin that the links of a [goodSite] name.
const String origin = 'https://example.test';

const String _text =
    'Dice roller for tabletop games. Roll any combination of polyhedral dice, '
    'keep the highest, and read the full breakdown of every throw. This text '
    'is in the initial HTML so an agent that never runs JavaScript reads it.';

String page(String title, String mirror, {bool isHome = false}) =>
    '<!doctype html><html lang="en"><head><title>$title</title>'
    '<link rel="alternate" type="text/markdown" href="$mirror">'
    '${isHome ? _homeHead : ''}</head><body><h1>$title</h1><p>$_text</p>'
    '<pre><code class="language-python">print("d20")</code></pre>'
    '<nav><a href="/">Home</a> <a href="/about/">About</a> '
    '<a href="/llms.txt">llms.txt</a></nav></body></html>';

const String _homeHead =
    '<link rel="ai-catalog" href="/.well-known/ai-catalog.json">'
    '<link rel="alternate" type="text/plain" href="/llms.txt">'
    '<script type="application/ld+json">'
    '{"@context": "https://schema.org", "@type": "WebSite"}</script>';

String mirror(String title) =>
    "# $title\n\n$_text\n\n```python\nprint('d20')\n```\n";

/// A site that passes every check, by path; [at] is its origin.
Map<String, String> goodSite([String at = origin]) => {
  'index.html': page('Dice', '/index.md', isHome: true),
  'index.md': mirror('Dice'),
  'about/index.html': page('About', '/about/index.md'),
  'about/index.md': mirror('About'),
  '404.html': '<!doctype html><body><h1>Not found</h1><p>No page here.</p>',
  'robots.txt':
      '# robots.txt\nUser-agent: *\nDisallow: /search/\n\n'
      'Sitemap: $at/sitemap.xml\n',
  'sitemap.xml':
      '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
      '  <url><loc>$at/</loc></url>\n'
      '  <url><loc>$at/about/</loc></url>\n</urlset>\n',
  'llms.txt':
      '# Dice\n> A dice roller for tabletop games.\n\nProse.\n\n## Pages\n'
      '- [Home]($at/): what it does\n- [About]($at/about/): who made it\n',
  '.well-known/ai-catalog.json': jsonEncode({
    'specVersion': '1.0',
    'host': {'displayName': 'kuhy'},
    'entries': [
      {'identifier': 'urn:x', 'type': 'text/plain', 'url': '$at/llms.txt'},
    ],
  }),
  'openapi.json': jsonEncode({
    'openapi': '3.1.0',
    'paths': {
      '/roll': {
        'get': {'operationId': 'roll'},
        'post': {'summary': 'x'},
      },
    },
  }),
};

const Map<String, List<String>> _bits = {
  'html': [
    '<p>', '</p>', '<div class="a">d</div>', //
    '<title>T</title>',
    '<script src="/app.js"></script>', '<style>p{}</style>', '<!-- a -->',
    '<noscript><a href="/no/">no</a> no script</noscript>',
    '<template><a href="/t/">t</a>hidden</template>',
    '<svg><text>svg</text></svg>', '&amp;', '&nbsp;', '&copy;',
    '<pre><code>x = 1</code></pre>', '<pre>plain</pre>', '<code>c</code>',
    '<pre class="lang-js"><code>x</code></pre>',
    '<pre><code data-lang="go">x</code></pre>',
    '<pre><code class="my-language-x">y</code></pre>',
    '<a href="about/">rel</a>', '<a href="../x">up</a>', '<a href="#a">h</a>',
    '<a href="https://other.test/">o</a>', '<a href="//example.test/b">b</a>',
    '<a href="mailto:a@b.test">m</a>', '<a href=" /space/ ">s</a>',
    '<a href="?q=1">q</a>', '<a href="./a/../b/./c">d</a>', '<a>none</a>',
    '<link rel="ALTERNATE nofollow" type="Text/Markdown" href="m.md">',
    '<link rel="ai-catalog" href="/other.json">', '<link href="/llms.txt">',
    '<script type="application/ld+json">[]</script>',
    '<script type="application/ld+json">{"@graph": []}</script>',
    '<script type="application/ld+json">{"a": 1}</script>',
    '<script type="Application/LD+JSON">{bad}</script>',
    'document.modelContext', '\u00a0', '\x1c', '\ufeff', 'é', '😀', '\n', '  ',
    '<br/>', '<img src="a.png" alt="x">', '<textarea>t</textarea>',
  ],
  'md': [
    '```\n', '```dart\n', '~~~\n', '~~~~ sh\n', '````\n', '   ```\n', '\n', //
    '    ```\n', '\r\n', '<html>', '<head', 'text', '\u2028', '\x0b', '``` \n',
  ],
  'txt': [
    '\n', '# T', '# ', '> ', '## S\n', '- [a](/about/): x\n', '* [b](/no)\n', //
    '-  [c]($origin/x/ y)\n', '- [](/z)\n', '\ufeff', '\u00a0', '\x85', '\r',
    'User-agent: GPTBot\n', 'user-agent:*\n', 'Disallow: /\n', 'Allow: /*\n',
    'Disallow:\n', 'DISALLOW : /* # c\n', 'Sitemap: /sitemap.xml\n', ':', '#',
    'Sitemap:https://other.test/s.xml\n', 'sitemap: $origin/no.xml\n',
    '<!DOCTYPE html>', '<head>',
  ],
  'xml': [
    '\n', ' ', '<url>', '</url>', '<loc>', '</loc>', '<loc/>', '&amp;', '&', //
    '&nbsp;', '<!-- c -->', '<![CDATA[/about/]]>', '<loc>$origin/new/</loc>',
    '<loc>https://other.test/</loc>', '<loc>  </loc>', ']]>', '<x:loc>a',
    '<image xmlns="u"><loc>$origin/i/</loc></image>', '\x01', '"',
    '<?pi x?>', '<a b="1" b="2"/>', 'text', '<',
  ],
  'json': [
    '{', '}', '[', ']', ',', '"', ':', 'null', '1', '"url": "/llms.txt",', //
    '"data": 1,', '"specVersion": "1",', r'"specVersion": "2.0\n",', '\ufeff',
    '"host": {},', '"host": null,', '"entries": 3,', '"operationId": "",', ' ',
    '{"type": "application/mcp-server-card+json"},', '"identifier": 1,',
  ],
};

const Map<String, List<String>> _whole = {
  'html': ['', '<html><head><title>App</title></head><body></body></html>'],
  'md': ['', ' \n', '<!doctype html><p>x</p>'],
  'txt': ['', '<html><body>app</body></html>', '# T\n\n## A\n- [x](/y)\n'],
  'xml': [
    '',
    '<html/>',
    '<urlset/>',
    '<sitemapindex><sitemap><loc>/a.xml</loc>'
        '</sitemap><sitemap><loc>$origin/sitemap.xml</loc></sitemap>'
        '</sitemapindex>',
  ],
  'json': ['', 'null', '[]', '{}', '"x"', 'NaN', '{"entries": [1, {}]}'],
};

// After a tag, but not inside of a script, a title or an image: there one odd
// tag is read one way by a browser and another way by Python.
final RegExp _tagEnd = RegExp(
  r'<(script|title|svg)\b.*?</\1>|<[^>]*>',
  dotAll: true,
);

// Tags that belong in the head: any other tag starts the body.
final RegExp _forHead = RegExp('<(?:link|script|style|title|!--)');

/// [text] with a few random edits that fit the kind of file [name] is.
String damaged(Random random, String name, String text) {
  final kind = name.split('.').last;
  T one<T>(List<T> from) => from[random.nextInt(from.length)];
  if (random.nextInt(6) == 0) return one(_whole[kind]!);
  var out = text;
  for (var i = random.nextInt(4); i >= 0; i--) {
    // Most edits go to a border of a tag or a line, where they mean something.
    final border = kind == 'html' ? _tagEnd : RegExp(r'[>\n,{}\[\]]');
    final ends = [for (final match in border.allMatches(out)) match.end];
    final at = ends.isEmpty || kind != 'html' && random.nextInt(5) == 0
        ? random.nextInt(out.length + 1)
        : one(ends);
    final cut = kind != 'html' && random.nextInt(4) == 0
        ? min(out.length, at + random.nextInt(60))
        : at;
    final inHead = kind == 'html' && at <= out.indexOf('<body>');
    out = out.replaceRange(
      at,
      cut,
      one([
        for (final bit in _bits[kind]!)
          if (!inHead || bit.startsWith(_forHead)) bit,
      ]),
    );
  }
  return out;
}

/// A [goodSite] with some of its files gone or damaged.
Map<String, String> randomSite(Random random, [String at = origin]) => {
  for (final MapEntry(key: name, value: text) in goodSite(at).entries)
    if (random.nextInt(12) != 0)
      name: random.nextInt(3) == 0
          ? damaged(random, name, text).replaceAll(origin, at)
          : text,
};

/// Writes [site] to the folder [root].
void writeSite(Directory root, Map<String, String> site) {
  for (final MapEntry(key: name, value: text) in site.entries) {
    File('${root.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }
}
