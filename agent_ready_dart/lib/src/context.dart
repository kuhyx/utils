import 'package:agent_ready/src/formats.dart';
import 'package:agent_ready/src/report.dart';
import 'package:agent_ready/src/scan.dart';
import 'package:agent_ready/src/site.dart';
import 'package:python_compat/python_compat.dart';

/// The homepage.
const String home = '/';

/// The site map for agents.
const String llms = '/llms.txt';

/// The AI Catalog.
const String catalog = '/.well-known/ai-catalog.json';

/// The types a markdown file may have.
const List<String> textTypes = ['text/plain', 'text/markdown'];

/// What the checks of one run share.
class Context {
  /// Creates the state for a run over [site].
  Context(
    this.site,
    this.report, {
    this.minText = 100,
    this.maxPages = 40,
    this.act = false,
  });

  /// The site.
  final Site site;

  /// Where the verdicts go.
  final Report report;

  /// The least visible text of a page, in characters.
  final int minText;

  /// How many pages of a live site to get.
  final int maxPages;

  /// Whether the act stage is on.
  final bool act;

  /// The robots.txt, once it was found and is text.
  String? robots;

  /// The pages in the sitemap, once it was read.
  List<String> sitemapPages = [];

  final Map<String, PageScan> _scans = {};

  /// Whether [site] is a live one.
  bool get live => site.live;

  /// The first [maxPages] of [items]; a build folder is free, so all of them.
  List<String> cap(List<String> items) =>
      live ? [...items.take(maxPages < 0 ? 0 : maxPages)] : items;

  /// The page at [path], and what an agent sees in it.
  Future<(Response, PageScan)> page(String path) async {
    final answer = await site.get(path);
    final scan = _scans[path] ??= PageScan(
      answer.status == 200 ? answer.text : '',
    );
    return (answer, scan);
  }

  /// What is wrong with the content type of [answer].
  List<String> typeProblem(Response answer, List<String> allowed, String what) {
    if (!live || allowed.contains(answer.type)) return [];
    if (answer.type.endsWith('+xml') &&
        allowed.any((type) => type.endsWith('+xml'))) {
      return [];
    }
    final type = answer.type.isEmpty ? 'no content-type' : answer.type;
    return ['$what served as $type, want ${allowed.join(' or ')}'];
  }

  /// Whether [path] is there, and not as the HTML page some hosts serve for
  /// every unknown path.
  Future<bool> exists(String path) async {
    final answer = await site.get(path);
    final isPage = path.endsWith('/') || path.endsWith('.html');
    return answer.status == 200 && (isPage || !looksLikeHtml(answer.text));
  }
}

final RegExp _nextLink = RegExp(',[$pythonSpaceClass]*(?=<)');
final RegExp _link = RegExp('^[$pythonSpaceClass]*<([^>]*)>(.*)');
final RegExp _rel = RegExp('rel="?([^";]+)"?');
final RegExp _spaces = RegExp('[$pythonSpaceClass]+');

/// The first address with [rel] (and [type]) in the `Link` header (RFC 8288).
String? linkHeaderHref(Response answer, String rel, [String? type]) {
  for (final part in (answer.headers['link'] ?? '').split(_nextLink)) {
    final match = _link.firstMatch(part);
    if (match == null) continue;
    final params = match[2]!.toLowerCase();
    final rels = _rel.firstMatch(params)?[1]?.split(_spaces) ?? const [];
    if (!rels.contains(rel)) continue;
    if (type == null ||
        params.contains('type="$type') ||
        params.contains('type=$type')) {
      return match[1];
    }
  }
  return null;
}
