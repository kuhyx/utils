// HTML has no blanks between its tags.
// ignore_for_file: no_adjacent_strings_in_list
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:math';

import 'package:devstats/src/render.dart';
import 'package:devstats/src/report_css.dart';
import 'package:python_compat/python_compat.dart';

/// Colours of unified-design-system, `cat-3` and `cat-2`: a pair that colour
/// blind people can tell apart.
const String _kuhy = '#C85A32';
const String _cmdr = '#398FC0';

/// Percent of the track that the longest bar fills; its number needs the rest.
const int _barShare = 82;

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#x27;');

String _track(
  String who,
  String label,
  double value,
  double peak,
  String colour,
) {
  final width = max(value, 0) / peak * _barShare;
  final bar = width > 0
      ? '<i class="bar" '
            'style="width:${pythonFixed(width, 1)}%;background:$colour" '
            'title="${_escape('$who $label: ${grouped(value)}')}"></i>'
      : '';
  return '<div class="track">$bar<span>${grouped(value)}</span></div>';
}

/// Pairs of bars, kuhy above Cmdr, for each calendar day.
String _chart(Spans spans) {
  final bars = [
    for (final MapEntry(key: span, value: got) in spans.entries)
      for (final (row, share) in shares)
        (
          '${span.shortLabel} · $row',
          got.net * share / span.days,
          span.locPerDay * share,
        ),
  ];
  final peak = bars.fold<double>(
    1,
    (top, bar) => max(top, max(bar.$2, bar.$3)),
  );
  final legend = [
    for (final (who, colour) in const [('kuhy', _kuhy), ('Cmdr', _cmdr)])
      '<span><i class="sw" style="background:$colour"></i>$who</span>',
  ].join();
  final rows = [
    for (final (label, kuhy, cmdr) in bars)
      '<div class="lab">${_escape(label)}</div><div class="pair">'
          '${_track('kuhy', label, kuhy, peak, _kuhy)}'
          '${_track('Cmdr', label, cmdr, peak, _cmdr)}</div>',
  ].join();
  return '<div class="legend">$legend</div>'
      '<div class="chart" role="img" aria-label="kuhy vs Cmdr LoC per day">'
      '$rows</div>';
}

String _table(Grid grid) {
  String cells(List<String> row, String tag) =>
      '<tr>${[for (final cell in row) '<$tag>${_escape(cell)}</$tag>'].join()}'
      '</tr>';
  final body = [for (final row in grid.rows) cells(row, 'td')].join();
  return '<h2>${_escape(grid.title)}</h2><div class="card scroll"><table>'
      '<thead>${cells(grid.head, 'th')}</thead><tbody>$body</tbody></table>'
      '</div>';
}

/// The report: one file without a script, so it opens from a disk.
String page(Spans spans, String date) =>
    '<!doctype html>\n'
    '<html lang="en"><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1">'
    '<title>devstats ${_escape(date)}</title><style>$reportCss</style></head>'
    '<body><main><div class="card">${_chart(spans)}</div>'
    '${gridsOf(spans).map(_table).join()}</main></body></html>\n';
