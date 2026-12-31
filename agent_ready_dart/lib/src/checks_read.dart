import 'dart:math';

import 'package:agent_ready/src/context.dart';
import 'package:agent_ready/src/formats.dart';
import 'package:agent_ready/src/report.dart';
import 'package:agent_ready/src/scan.dart';
import 'package:python_compat/python_compat.dart';

Future<List<String>> _pages(Context context) async {
  final Context(:report, :sitemapPages) = context;
  if (sitemapPages.isEmpty) {
    report.fail(
      'AR-READ-01',
      'sitemap yielded no pages; only the homepage was checked',
    );
  }
  final every = [
    ...{home, ...sitemapPages},
  ];
  final pages = context.cap(every);
  if (pages.length < every.length) {
    report.skip(
      'AR-READ-01',
      'checked ${pages.length} of ${every.length} pages (--max-pages); '
          'rest unchecked',
    );
  }
  await context.site.prefetch(pages);
  return pages;
}

/// AR-READ-01 text without JavaScript, 05 tagged code, 09 markdown mirrors.
Future<void> checkPages(Context context) async {
  final Context(:site, :report, :minText) = context;
  final pages = await _pages(context);
  final homepage = await site.get(home);
  final (noText, untagged) = (<String>[], <String>[]);
  var blocks = 0;
  for (final path in pages) {
    final (answer, scan) = await context.page(path);
    if (answer.status != 200) {
      noText.add('$path (HTTP ${answer.status})');
      continue;
    }
    final length = scan.text.runes.length;
    if (context.typeProblem(answer, ['text/html'], path).isNotEmpty) {
      final type = answer.type.isEmpty ? 'no content-type' : answer.type;
      noText.add('$path ($type)');
    } else if (path != home && answer.text == homepage.text) {
      noText.add('$path (byte-identical to the homepage shell)');
    } else if (length < minText) {
      noText.add('$path ($length chars of text < $minText)');
    }
    blocks += scan.codeBlocks;
    if (scan.untaggedCode > 0) {
      untagged.add('$path (${scan.untaggedCode} untagged <pre><code>)');
    }
  }
  report.verdict('AR-READ-01', [
    if (noText.isNotEmpty) 'answer not in initial HTML: ${summarize(noText)}',
  ], '${pages.length} pages carry >= $minText chars of text without JS');
  untagged.addAll(await _checkMirrors(context, pages));
  report.verdict('AR-READ-05', [
    if (untagged.isNotEmpty)
      'code without a language tag: ${summarize(untagged)}',
  ], '$blocks HTML code blocks (plus mirror fences) all language-tagged');
}

/// AR-READ-09; gives back the mirrors with untagged code, for AR-READ-05.
Future<List<String>> _checkMirrors(Context context, List<String> pages) async {
  final Context(:site, :report) = context;
  final (bad, untagged) = (<String>[], <String>[]);
  final targets = <String>[];
  for (final path in pages) {
    final (answer, scan) = await context.page(path);
    if (answer.status != 200) continue;
    var href = scan.linkHref('alternate', 'text/markdown');
    if (context.live) {
      href ??= linkHeaderHref(answer, 'alternate', 'text/markdown');
    }
    final target = href == null || href.isEmpty
        ? null
        : site.toPath(href, path);
    if (target == null) {
      bad.add('$path (no text/markdown alternate link)');
    } else {
      targets.add(target);
    }
  }
  await site.prefetch(targets);
  for (final target in targets) {
    final answer = await site.get(target);
    if (answer.status != 200) {
      bad.add('$target (HTTP ${answer.status})');
    } else if (context.typeProblem(answer, textTypes, target).isNotEmpty ||
        looksLikeHtml(answer.text) ||
        pythonStrip(answer.text).isEmpty) {
      final type = answer.type.isEmpty ? 'empty' : answer.type;
      bad.add('$target (not markdown: $type)');
    } else if (untaggedFences(answer.text) case final count when count > 0) {
      untagged.add('$target ($count untagged fences)');
    }
  }
  report.verdict('AR-READ-09', [
    if (bad.isNotEmpty) 'markdown mirror missing/broken: ${summarize(bad)}',
  ], '${targets.length} pages advertise a working markdown mirror');
  return untagged;
}

String _token() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 12; i++) random.nextInt(16).toRadixString(16),
  ].join();
}

/// AR-READ-02: an unknown path is a real 404; a build folder has a 404.html.
Future<void> checkStatusCodes(Context context) async {
  final Context(:site, :report) = context;
  final probe = '/agentready-probe-${_token()}';
  if (!context.live) {
    final answer = await site.get(probe);
    final text = PageScan(answer.text).text;
    report.verdict('AR-READ-02', [
      if (answer.status != 404 || text.runes.length < 10)
        'no 404.html with real text in the build output',
    ], '404.html exists for unknown paths');
    return;
  }
  final probes = [probe, '$probe/page.html'];
  await site.prefetch(probes);
  final bad = <String>[];
  for (final path in probes) {
    final status = (await site.get(path)).status;
    if (status != 404 && status != 410) bad.add('$path -> HTTP $status');
  }
  report.verdict('AR-READ-02', [
    if (bad.isNotEmpty)
      'soft 404, unknown paths must return 404: ${bad.join(', ')}',
  ], 'unknown paths return 404');
}

/// AR-READ-03: the homepage has real links. AR-READ-08: it has JSON-LD.
Future<void> checkHomepage(Context context) async {
  final Context(:site, :report) = context;
  final (answer, scan) = await context.page(home);
  final links = {
    for (final href in scan.anchors)
      if (!href.startsWith(RegExp('#|javascript:|mailto:'))) ?site.toPath(href),
  }..remove(home);
  report
    ..verdict('AR-READ-03', [
      if (answer.status != 200 || links.isEmpty)
        'homepage HTML has no <a href> links to other pages',
    ], 'homepage links ${links.length} pages in raw HTML')
    ..verdict('AR-READ-08', [
      if (scan.goodData == 0)
        'homepage has no <script type="application/ld+json"> with @context',
      if (scan.badData > 0)
        '${scan.badData} JSON-LD blocks fail to parse or lack @context',
    ], 'homepage carries ${scan.goodData} JSON-LD blocks');
}

/// AR-READ-06: the homepage links to the files made for agents.
Future<void> checkDiscoveryLinks(Context context) async {
  final Context(:site, :report) = context;
  final (_, scan) = await context.page(home);
  final linked = {
    for (final href in scan.anchors) site.toPath(href),
    for (final link in scan.links) site.toPath(link.href),
  };
  for (final path in [llms, catalog, if (context.act) '/openapi.json']) {
    report.verdict('AR-READ-06', [
      if (!await context.exists(path)) '$path does not exist',
      if (!linked.contains(path))
        '$path is not linked from the homepage (<link> or <a>)',
    ], '$path exists and is linked from the homepage');
  }
}

/// AR-READ-07: llms.txt has the shape of the spec, and its links work.
Future<void> checkLlms(Context context) async {
  final Context(:site, :report) = context;
  final answer = await site.get(llms);
  if (answer.status != 200) {
    report.fail('AR-READ-07', '$llms: HTTP ${answer.status}');
    return;
  }
  final broken = <String>[];
  if (!looksLikeHtml(answer.text)) {
    final paths = context.cap([
      for (final url in llmsLinks(answer.text)) ?site.toPath(url, llms),
    ]);
    await site.prefetch(paths);
    for (final path in paths) {
      if ((await site.get(path)).status != 200) broken.add(path);
    }
  }
  report.verdict('AR-READ-07', [
    ...context.typeProblem(answer, textTypes, llms),
    ...llmsProblems(answer.text),
    if (broken.isNotEmpty) 'broken links: ${summarize(broken)}',
  ], '$llms has H1, summary and link lists');
}

/// What only a person can judge, named so that nothing goes missing.
Future<void> skipManual(Context context) async => context.report
  ..skip(
    'AR-FIND-02',
    'first-party docs page answering user questions: manual review',
  )
  ..skip('AR-READ-04', "docs pages answer users' tasks: manual review")
  ..skip('AR-READ-11', 'pricing page: n/a for sites without paid plans');
