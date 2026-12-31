import 'dart:convert';
import 'dart:io';

import 'package:agent_ready/agent_ready.dart';
import 'package:agent_ready/src/report.dart';
import 'package:agent_ready/src/site.dart';
import 'package:test/test.dart';

import 'sites.dart';

/// What a server says: status, content type, body and more headers.
typedef _Answer = (int, String, String, Map<String, String>);

const Map<String, String> _types = {
  'html': 'text/html; charset=utf-8',
  'md': 'text/markdown',
  'txt': 'text/plain',
  'xml': 'application/xml',
  'json': 'application/json',
};

class _Flaky extends Site {
  _Flaky() : super('https://flaky.test');

  int attempts = 0;

  @override
  bool get live => true;

  @override
  Future<Response> fetch(String path, String agent) async {
    attempts++;
    throw const Undeterminable('boom');
  }
}

void main() {
  late HttpServer server;
  late String url;
  late Map<String, String> site;
  // Gives another answer than the site would, or null.
  late _Answer? Function(HttpRequest request) special;

  _Answer answer(HttpRequest request) {
    final path = request.uri.path;
    if (special(request) case final answer?) return answer;
    final name = path.endsWith('/') ? '${path}index.html' : path;
    final text = site[name.replaceFirst(RegExp('^/+'), '')];
    if (text == null) return (404, _types['html']!, site['404.html']!, {});
    return (
      200,
      _types[name.split('.').last]!,
      text,
      {
        if (path == '/')
          'link': '</.well-known/ai-catalog.json>; rel=ai-catalog',
      },
    );
  }

  setUp(() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    url = 'http://127.0.0.1:${server.port}';
    site = goodSite(url);
    special = (_) => null;
    server.listen((request) async {
      final (status, type, body, headers) = answer(request);
      await request.drain<void>();
      final response = request.response..statusCode = status;
      response.headers.set('content-type', type);
      headers.forEach(response.headers.set);
      response.add(utf8.encode(body));
      await response.close();
    });
  });
  tearDown(() => server.close(force: true));

  Future<(int, List<String>)> run([List<String> flags = const []]) async {
    final out = StringBuffer();
    final code = await runAgentReady(['url', url, ...flags], out: out);
    return (code, const LineSplitter().convert('$out'));
  }

  test('a good site passes', () async {
    final (code, lines) = await run();
    expect(lines.where((line) => line.startsWith('FAIL')), isEmpty);
    expect(code, 0);
    expect(lines, contains(startsWith('PASS AR-READ-02 ')));
  });

  test('the homepage for every path fails, though all is 200', () async {
    special = (_) => (200, 'text/html', site['index.html']!, {});
    final (code, lines) = await run(['--act']);
    expect(code, 1);
    for (final id in [
      ...['FIND-01', 'FIND-03', 'FIND-04', 'READ-01', 'READ-02', 'READ-07'],
      ...['READ-09', 'ACT-03', 'ACT-10'],
    ]) {
      expect(lines, contains(startsWith('FAIL AR-$id ')));
    }
    expect(
      lines,
      contains(allOf(startsWith('FAIL AR-FIND-01'), contains('text/html'))),
    );
    expect(
      lines,
      contains(allOf(contains('AR-READ-06'), contains('does not exist'))),
    );
  });

  test('an agent that gets a 403 or a challenge page', () async {
    for (final status in [403, 200]) {
      special = (request) =>
          request.headers.value('user-agent')!.contains('GPTBot')
          ? (status, 'text/html', '<html>Just a moment...</html>', {})
          : null;
      final (code, lines) = await run();
      expect(code, 1);
      expect(
        lines,
        contains(allOf(startsWith('FAIL AR-FIND-01'), contains('GPTBot'))),
      );
    }
  });

  test('a sitemap on another host', () async {
    site['robots.txt'] =
        'User-agent: *\nDisallow:\nSitemap: https://other.test/sitemap.xml\n';
    final (code, lines) = await run();
    expect(code, 1);
    expect(
      lines,
      contains(contains('is on another host: https://other.test/sitemap.xml')),
    );
  });

  test('a markdown mirror that only the Link header names', () async {
    final bare = site['index.html']!.replaceFirst(
      '<link rel="alternate" type="text/markdown" href="/index.md">',
      '',
    );
    special = (request) => request.uri.path == '/'
        ? (
            200,
            'text/html',
            bare,
            {'link': '</index.md>; rel="alternate"; type="text/markdown"'},
          )
        : null;
    final (_, lines) = await run();
    expect(lines, contains(startsWith('PASS AR-READ-09 2 pages')));
  });

  test('a page with the wrong content type', () async {
    special = (request) => request.uri.path == '/about/'
        ? (200, 'text/plain', site['about/index.html']!, {})
        : null;
    final (_, lines) = await run();
    expect(
      lines,
      contains(
        'FAIL AR-READ-01 answer not in initial HTML: /about/ (text/plain)',
      ),
    );
  });

  test('MCP: an answer passes, a login needs WWW-Authenticate', () async {
    for (final (answer, start) in [
      ((200, 'application/json', '{"jsonrpc":"2.0","result":{}}'), 'PASS'),
      ((401, 'application/json', '{}'), 'FAIL'),
      ((404, 'text/html', ''), 'FAIL'),
    ]) {
      final (status, type, body) = answer;
      special = (request) =>
          request.uri.path == '/mcp' ? (status, type, body, {}) : null;
      final (_, lines) = await run(['--act']);
      expect(lines, contains(startsWith('$start AR-ACT-03')));
      expect(lines, contains(startsWith('$start AR-ACT-10')));
    }
    special = (request) => request.uri.path == '/mcp'
        ? (401, 'text/plain', '', {'www-authenticate': 'Bearer'})
        : null;
    expect((await run(['--act'])).$2, contains(startsWith('PASS AR-ACT-03')));
  });

  test('--max-pages says how many pages it left out', () async {
    final (_, lines) = await run(['--max-pages', '1']);
    expect(lines, contains(startsWith('SKIP AR-READ-01 checked 1 of 2 pages')));
  });

  test('nobody there is exit 3', () async {
    await server.close(force: true);
    expect((await run()).$1, 3);
  });

  test('a failure is kept, and no time left is one', () async {
    final site = _Flaky();
    await site.prefetch(['/a', '/b', '/a']);
    expect(site.attempts, 2);
    await expectLater(site.get('/a'), throwsA(isA<Undeterminable>()));
    expect(site.attempts, 2);
    final late = HttpSite('https://budget.test/x', budget: Duration.zero);
    addTearDown(late.close);
    await expectLater(late.get('/'), throwsA(isA<Undeterminable>()));
  });
}
