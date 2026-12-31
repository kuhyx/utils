import 'package:agent_ready/src/context.dart';
import 'package:agent_ready/src/formats.dart';
import 'package:agent_ready/src/report.dart';
import 'package:agent_ready/src/url.dart';

/// The agents the spec names: they train, index, or fetch for a user.
const Map<String, String> agents = {
  'ClaudeBot':
      'Mozilla/5.0 AppleWebKit/537.36 (KHTML, like Gecko; compatible; '
      'ClaudeBot/1.0; +claudebot@anthropic.com)',
  'GPTBot':
      'Mozilla/5.0 AppleWebKit/537.36 (KHTML, like Gecko; compatible; '
      'GPTBot/1.1; +https://openai.com/gptbot)',
  'Claude-SearchBot': 'Claude-SearchBot/1.0',
  'OAI-SearchBot': 'OAI-SearchBot/1.0; +https://openai.com/searchbot',
  'Claude-User': 'Claude-User/1.0',
  'ChatGPT-User': 'ChatGPT-User/1.0; +https://openai.com/bot',
};

const List<String> _challenge = [
  'just a moment', 'cf-chl', 'challenge-platform', 'attention required', //
  'captcha',
];

const List<String> _xmlTypes = [
  'application/xml', 'text/xml', 'application/rss+xml', //
];

/// AR-FIND-01: robots.txt is there, is plain text and blocks no agent.
Future<void> checkRobots(Context context) async {
  final Context(:site, :report) = context;
  final answer = await site.get('/robots.txt');
  if (answer.status != 200) {
    report.fail('AR-FIND-01', '/robots.txt: HTTP ${answer.status}');
    return;
  }
  final problems = context.typeProblem(answer, ['text/plain'], '/robots.txt');
  if (looksLikeHtml(answer.text)) {
    problems.add('/robots.txt body is an HTML page (SPA fallback?)');
    report.fail('AR-FIND-01', problems.join('; '));
    return;
  }
  context.robots = answer.text;
  final groups = parseRobots(answer.text);
  final blocked = [
    for (final group in groups)
      if (group.blocksAll) ...group.agents,
  ];
  report.verdict('AR-FIND-01', [
    ...problems,
    if (!groups.any((group) => group.agents.contains('*')))
      "no 'User-agent: *' group (spec: one rule for all agents)",
    if (blocked.isNotEmpty) 'blanket Disallow for: ${blocked.join(', ')}',
  ], 'robots.txt is plain text, has a * group and blocks no agent');
}

/// AR-FIND-01: the homepage answers each agent, with no bot challenge.
Future<void> checkAgentAccess(Context context) async {
  final Context(:site, :report) = context;
  if (!context.live) {
    report.skip('AR-FIND-01', 'agent user-agent fetches need url mode');
    return;
  }
  final base = await site.get(home);
  await site.prefetch([home], [...agents.values]);
  final bad = <String>[];
  for (final MapEntry(key: name, value: agent) in agents.entries) {
    final answer = await site.get(home, agent);
    if (answer.status != 200) {
      bad.add('$name HTTP ${answer.status}');
    } else if (answer.text != base.text) {
      final text = answer.text;
      final start = text.length > 20000 ? text.substring(0, 20000) : text;
      if (_challenge.any(start.toLowerCase().contains)) {
        bad.add('$name got a challenge page');
      }
    }
  }
  report.verdict(
    'AR-FIND-01',
    bad,
    'homepage 200 for ${agents.keys.join(', ')}',
  );
}

/// The sitemaps that robots.txt names.
List<String> sitemapPaths(Context context) {
  final Context(:site, :report, :robots) = context;
  final urls = robotsSitemaps(robots ?? '');
  if (urls.isNotEmpty && !context.live) {
    site.origin = SplitUrl(urls.first).origin;
  }
  final paths = [for (final url in urls) ?site.toPath(url)];
  if (robots == null) {
    report.fail('AR-FIND-03', 'no valid robots.txt to reference the sitemap');
  } else if (urls.isEmpty) {
    report.fail('AR-FIND-03', "robots.txt has no 'Sitemap:' line");
  } else if (paths.isEmpty) {
    report.fail(
      'AR-FIND-03',
      'robots.txt Sitemap is on another host: ${urls.first}',
    );
  } else {
    report.ok('AR-FIND-03', 'robots.txt references ${summarize(urls)}');
  }
  return paths.isEmpty ? ['/sitemap.xml'] : paths;
}

Future<(String, List<String>)> _readSitemap(
  Context context,
  String path,
  List<String> problems,
) async {
  final answer = await context.site.get(path);
  if (answer.status != 200) {
    problems.add('$path: HTTP ${answer.status}');
    return ('', <String>[]);
  }
  problems.addAll(context.typeProblem(answer, _xmlTypes, path));
  try {
    return parseSitemap(answer.body);
  } on FormatException catch (error) {
    problems.add('$path: ${error.message}');
    return ('', <String>[]);
  }
}

/// AR-FIND-03: robots.txt names a sitemap, valid, with pages of this site.
Future<void> checkSitemap(Context context) async {
  final Context(:site, :report) = context;
  final (problems, locs) = (<String>[], <String>[]);
  for (final path in sitemapPaths(context).take(5)) {
    final (kind, found) = await _readSitemap(context, path, problems);
    if (kind != 'sitemapindex') {
      locs.addAll(found);
      continue;
    }
    final children = [for (final url in found.take(10)) ?site.toPath(url)];
    for (final child in children) {
      locs.addAll((await _readSitemap(context, child, problems)).$2);
    }
  }
  if (locs.isNotEmpty &&
      !context.live &&
      site.origin.endsWith('dist.invalid')) {
    site.origin = SplitUrl(locs.first).origin;
  }
  final pages = [for (final loc in locs) ?site.toPath(loc)];
  if (pages.length < locs.length) {
    problems.add(
      '${locs.length - pages.length} <loc> URLs are not on ${site.origin}',
    );
  }
  if (locs.isEmpty && problems.isEmpty) {
    problems.add('sitemap has no <loc> entries');
  }
  context.sitemapPages = [...pages.toSet()];
  report.verdict(
    'AR-FIND-03',
    problems,
    'sitemap lists ${context.sitemapPages.length} pages',
  );
}

/// AR-FIND-04: a valid AI Catalog that lists llms.txt and that the homepage
/// links to, in its head and in its `Link` header.
Future<void> checkCatalog(Context context) async {
  final Context(:site, :report) = context;
  report.verdict(
    'AR-FIND-04',
    await _catalogProblems(context),
    '$catalog is a valid AI Catalog',
  );
  bool leads(String? href) => href != null && site.toPath(href) == catalog;
  final (answer, scan) = await context.page(home);
  report.verdict('AR-FIND-04', [
    if (!leads(scan.linkHref('ai-catalog')))
      'homepage head lacks <link rel="ai-catalog" href="$catalog">',
  ], 'homepage head links the catalog');
  if (!context.live) {
    report.skip(
      'AR-FIND-04',
      'HTTP Link header can only be checked in url mode',
    );
    return;
  }
  const noHeader =
      'homepage response lacks HTTP header Link: <...ai-catalog.json>; '
      'rel="ai-catalog"';
  report.verdict('AR-FIND-04', [
    if (!leads(linkHeaderHref(answer, 'ai-catalog'))) noHeader,
  ], 'homepage sends the ai-catalog Link header');
}

Future<List<String>> _catalogProblems(Context context) async {
  final site = context.site;
  final answer = await site.get(catalog);
  if (answer.status != 200) return ['$catalog: HTTP ${answer.status}'];
  final problems = context.typeProblem(answer, [
    'application/ai-catalog+json',
    'application/json',
  ], catalog);
  final Object? json;
  try {
    json = jsonOf(answer.body);
  } on FormatException {
    return [...problems, '$catalog is not JSON'];
  }
  final listed = catalogValues(json, 'url').map(site.toPath);
  return [
    ...problems,
    ...catalogProblems(json),
    if (await context.exists(llms) && !listed.contains(llms))
      'catalog has no entry for /llms.txt',
  ];
}
