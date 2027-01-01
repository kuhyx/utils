import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:focus_project/src/interval.dart';
import 'package:focus_project/src/json.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';
import 'package:python_compat/python_compat.dart';

// A window that was open at midnight began before it.
const double _lookbackSeconds = 3600;
const Duration _patience = Duration(seconds: 5);
const int _shortestStem = 4;
const List<String> _browsers = [
  'helium',
  'librewolf',
  'firefox',
  'chrom',
  'brave',
  'vivaldi',
  'opera',
  'msedge',
  'zen',
];

typedef _Tracker = ({String url, String token});

/// The time on the sites of a project, as the tracker of windows saw it.
///
/// A host that also reports when nobody was there counts only the time with a
/// person. Throws if there is a tracker and it does not answer.
extension BrowserSource on FocusProjects {
  /// The spans of [day] on the sites of [project]; none without a tracker.
  Future<List<Interval>> browserIntervals(Day day, Project project) async {
    final wanted = _Needles(project.sitePatterns);
    final tracker = wanted.full.isEmpty ? null : _tracker();
    if (tracker == null) return const [];
    final (start, end) = dayBounds(day);
    final window =
        '?start=${_stamp(start - _lookbackSeconds)}'
        '&end=${_stamp(end)}';
    final client = HttpClient()..connectionTimeout = _patience;
    try {
      Future<Object?> get(String path) => _getJson(client, tracker, path);
      Future<List<Map<String, Object?>>> events(
        Map<String, Object?> bucket,
      ) async => [
        for (final item
            in (await get('/api/0/buckets/${bucket['id']}/events$window'))!
                as List)
          rowOf(item),
      ];

      final buckets = [
        for (final item in rowOf(await get('/api/0/buckets')).values)
          rowOf(item),
      ];
      final present = <Object?, List<Interval>>{};
      final onSite = <Object?, List<Interval>>{};
      for (final bucket in buckets) {
        final host = bucket['hostname'];
        switch (bucket.need('type')) {
          case 'afkstatus':
            present.putIfAbsent(host, () => []).addAll([
              for (final event in await events(bucket))
                if (rowOf(event['data'])['status'] == 'not-afk') _spanOf(event),
            ]);
          case 'currentwindow':
            onSite.putIfAbsent(host, () => []).addAll([
              for (final event in await events(bucket))
                if (wanted.isIn(rowOf(event['data']))) _spanOf(event),
            ]);
        }
      }
      return [
        for (final MapEntry(key: host, value: spans) in onSite.entries)
          ...switch (present[host]) {
            null => merged(spans),
            final there => _common(merged(spans), merged(there)),
          },
      ];
    } finally {
      client.close(force: true);
    }
  }

  _Tracker? _tracker() {
    final text = pythonReadText(trackerEnv.path);
    if (text == null) return null;
    final values = <String, String>{};
    for (final line in pythonSplitLines(text).map(pythonStrip)) {
      final cut = line.indexOf('=');
      if (cut < 0 || line.startsWith('#')) continue;
      values[pythonStrip(line.substring(0, cut))] = pythonStrip(
        line.substring(cut + 1),
      ).replaceAll(RegExp('^[\'"]+|[\'"]+\$'), '');
    }
    final url = (values['KT_URL'] ?? '').replaceFirst(RegExp(r'/+$'), '');
    return url.isEmpty ? null : (url: url, token: values['KT_TOKEN'] ?? '');
  }
}

Future<Object?> _getJson(
  HttpClient client,
  _Tracker tracker,
  String path,
) async {
  final address = Uri.parse('${tracker.url}$path');
  final request = await client.getUrl(address).timeout(_patience);
  if (tracker.token.isNotEmpty) {
    request.headers.set('Authorization', 'Bearer ${tracker.token}');
  }
  final response = await request.close().timeout(_patience);
  if (response.statusCode != HttpStatus.ok) {
    throw HttpException('status ${response.statusCode}', uri: address);
  }
  final bytes = BytesBuilder(copy: false);
  await response.timeout(_patience).forEach(bytes.add);
  return pythonJsonDecode(utf8.decode(bytes.takeBytes()));
}

String _stamp(double seconds) {
  final time = DateTime.fromMillisecondsSinceEpoch(
    (seconds * 1000).round(),
    isUtc: true,
  );
  return Uri.encodeQueryComponent(time.toIso8601String());
}

Interval _spanOf(Map<String, Object?> event) {
  final at = pythonInstantOf(event['timestamp']);
  final length = pythonFloatOf(event['duration'] ?? 0);
  if (at == null || length == null) {
    throw FormatException('an event with no time: $event');
  }
  return (secondsOf(at), secondsOf(at) + length);
}

List<Interval> _common(List<Interval> left, List<Interval> right) => [
  for (final (start, end) in left)
    for (final (from, to) in right)
      if (min(end, to) > max(start, from)) (max(start, from), min(end, to)),
];

/// What to look for in a window: whole names of sites, and for the title of a
/// browser, which has the name of the page, the first part of each.
class _Needles {
  _Needles(List<String> patterns)
    : full = [
        for (final pattern in patterns)
          if (_plain(pattern) case final plain when plain.isNotEmpty) plain,
      ];

  static String _plain(String pattern) =>
      pythonStrip(pattern).toLowerCase().replaceFirst(RegExp(r'^www\.'), '');

  final List<String> full;

  late final List<String> _stems = [
    for (final pattern in full)
      if (pattern.contains('.') &&
          pattern.split('.').first.runes.length >= _shortestStem)
        pattern.split('.').first,
  ];

  bool isIn(Map<String, Object?> data) {
    String field(String key) =>
        data.containsKey(key) ? pythonStrOf(data[key]).toLowerCase() : '';
    final (title, app) = (field('title'), field('app'));
    final all = [
      field('url'),
      title,
      app,
      field('package'),
    ].join(' ').replaceAll('www.', '');
    return full.any(all.contains) ||
        (_browsers.any(app.contains) && _stems.any(title.contains));
  }
}
