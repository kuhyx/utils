import 'dart:math';

import 'package:devstats/src/aggregate.dart';
import 'package:devstats/src/article.dart';
import 'package:devstats/src/discover.dart';
import 'package:devstats/src/excludes.dart';
import 'package:python_compat/python_compat.dart';

/// One table: the terminal and the web page show the same cells.
typedef Grid = ({String title, List<String> head, List<List<String>> rows});

/// What came in each span of the article.
typedef Spans = Map<Span, Totals>;

const String _dash = '—';

/// As it is, and with the discount of the article.
const List<(String, double)> shares = [('raw', 1), ('×0.67', aiDiscount)];

/// A whole number with a comma after each three digits.
String grouped(num value) => pythonFixed(
  value.toDouble(),
  0,
).replaceAllMapped(RegExp(r'(?<=\d)(?=(?:\d{3})+$)'), (_) => ',');

Grid _calendarDays(Spans spans) => (
  title: 'LoC per calendar day vs Cmdr',
  head: const [
    ...['window', 'row', 'kuhy net LoC/day', 'ins/day', 'del/day'],
    'Cmdr LoC/day',
  ],
  rows: [
    for (final MapEntry(key: span, value: got) in spans.entries) ...[
      for (final (row, share) in shares)
        [
          span.label,
          row,
          for (final lines in [
            got.net,
            got.added(Bucket.code),
            got.removed(Bucket.code),
          ])
            grouped(lines * share / span.days),
          grouped(span.locPerDay * share),
        ],
      [
        span.label,
        '+docs',
        for (final lines in [
          got.netWithDocs,
          got.added(Bucket.code) + got.added(Bucket.docs),
          got.removed(Bucket.code) + got.removed(Bucket.docs),
        ])
          grouped(lines / span.days),
        _dash,
      ],
    ],
  ],
);

Grid _activeDays(Spans spans) {
  final rows = <List<String>>[];
  for (final MapEntry(key: span, value: got) in spans.entries) {
    final active = max(got.activeDays, 1);
    for (final (row, share) in shares) {
      final lines = got.net * share / active;
      final cmdr = span.commitsPerWorkday;
      rows.add([
        ...[span.label, '${got.activeDays}', row, grouped(lines)],
        '$baselineLocPerWorkday',
        '${pythonFixed(lines / baselineLocPerWorkday, 1)}×',
        if (row == 'raw') ...[
          grouped(got.commits / active),
          if (cmdr == null) _dash else grouped(cmdr),
        ] else ...[
          '',
          '',
        ],
      ]);
    }
  }
  return (
    title: 'Per active day vs the 194 LoC/workday baseline',
    head: const [
      ...['window', 'active days', 'row', 'kuhy net LoC/active day'],
      ...['baseline LoC/workday', 'kuhy ÷ 194', 'kuhy commits/active day'],
      'Cmdr commits/workday',
    ],
    rows: rows,
  );
}

Grid _totals(Spans spans) => (
  title: 'Totals',
  head: const [
    ...['window', 'net code LoC', 'insertions', 'deletions', 'net +docs'],
    ...['excluded share', 'commits', 'tags', 'tags/week'],
    ...['Cmdr releases/week', 'repos with ≥1 tag'],
  ],
  rows: [
    for (final MapEntry(key: span, value: got) in spans.entries)
      [
        span.label,
        grouped(got.net),
        grouped(got.added(Bucket.code)),
        grouped(got.removed(Bucket.code)),
        grouped(got.netWithDocs),
        '${pythonFixed(got.excludedShare * 100, 0)}%',
        grouped(got.commits),
        '${got.tags}',
        pythonFixed(got.tags / (span.days / 7), 1),
        '~$releasesPerWeek',
        '${got.reposWithTags}',
      ],
  ],
);

/// Every table, in order.
List<Grid> gridsOf(Spans spans) => [
  _calendarDays(spans),
  _activeDays(spans),
  _totals(spans),
];

String _markdown(Grid grid) {
  String line(List<String> cells) => '| ${cells.join(' | ')} |\n';
  return '## ${grid.title}\n\n${line(grid.head)}'
      '|${'---|' * grid.head.length}\n${grid.rows.map(line).join()}';
}

/// The tables, as the terminal and the doc have them.
String report(Spans spans) => gridsOf(spans).map(_markdown).join('\n');

/// The [top] repos by net lines in the longest span; only for the terminal,
/// since it has their names. Below zero it leaves out that many at the end.
String topRepos(List<(String, Spans)> repos, int top) {
  final ranked = inOrder(
    repos,
    (a, b) => b.$2[Span.lifetime]!.net - a.$2[Span.lifetime]!.net,
  );
  return _markdown((
    title: 'Top repos',
    head: [
      'repo',
      for (final span in Span.values) 'net ${span.shortLabel}',
      'commits 300 d',
    ],
    rows: [
      for (final (name, spans) in ranked.take(
        top < 0 ? max(ranked.length + top, 0) : top,
      ))
        [
          name,
          for (final span in Span.values) grouped(spans[span]!.net),
          grouped(spans[Span.lifetime]!.commits),
        ],
    ],
  ));
}

String _excludeList() => [
  for (final bucket in [Bucket.excluded, Bucket.docs, Bucket.code])
    '- ${bucket.name}: ${[for (final (of, rule) in rules)
      if (of == bucket) '`$rule`'].join(', ')}\n',
].join();

/// The whole doc: sums only, no name of a repo.
String document(Spans spans, String date) =>
    '''
# devstats: kuhy vs "the 100x programmer" article

Generated $date by `python -m devstats compare --write` (utils/devstats).
Article: $articleUrl (Cmdr, posted 2026-10-24).

- kuhy: every repo under ~/src, each piece of work once (worktrees, clones
  and rewritten copies folded in), commits on the local default branch plus
  its `origin/` tracking ref as last fetched (each SHA once; nothing fetched
  or pulled), `--no-merges`, authored by kuhy's address (agent-made commits
  included). Committer date, local time.
- Net LoC = insertions − deletions of code paths. Docs/translations are left
  out of the headline like the article's; the "+docs" row adds them back.
- Cmdr's figures are per calendar day; the baseline (194) is per day with a
  push, so kuhy's per-active-day column divides by days with ≥1 counted commit.
- ×0.67 is the article's "Discount it by 33% to compensate for the AI bloat".

${report(spans)}
## Exclude list (first match wins)

${_excludeList()}''';
