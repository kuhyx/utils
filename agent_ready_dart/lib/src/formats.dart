import 'dart:convert';

import 'package:python_compat/python_compat.dart';
import 'package:xml/xml_events.dart';

const String _s = pythonSpaceClass;

final RegExp _linkItem = RegExp(
  '^[$_s]*[-*][$_s]+\\[[^\\]]+\\]\\(([^)$_s]+)\\)',
);
final RegExp _fence = RegExp('^[$_s]{0,3}(```+|~~~+)[$_s]*([^$_s]*)');
final RegExp _version = RegExp(r'^\p{Nd}+\.\p{Nd}+\n?$', unicode: true);
final RegExp _title = RegExp('^# [^$_s]');
final RegExp _left = RegExp('^[$_s]+');

/// Whether a body that should be text, XML or JSON is an HTML page.
bool looksLikeHtml(String text) {
  final start = text.replaceFirst(_left, '').runes.take(200);
  final head = String.fromCharCodes(start).toLowerCase();
  return head.startsWith('<!doctype html') ||
      head.startsWith('<html') ||
      head.contains('<head');
}

/// [bytes] as JSON; throws a [FormatException] if they are none.
Object? jsonOf(List<int> bytes) => pythonJsonDecodeBytes(switch (bytes) {
  [0xef, 0xbb, 0xbf, ...final rest] => rest,
  _ => bytes,
});

/// One group of robots.txt: its agents and its rules, in file order.
class RobotsGroup {
  /// The agents, lowercase.
  final List<String> agents = [];

  /// Each rule as its key (`allow` or `disallow`) and its path.
  final List<(String, String)> rules = [];

  /// Whether it keeps its agents off the whole site. An `Allow: /` in the same
  /// group wins, and an empty `Disallow:` allows everything.
  bool get blocksAll => _all('disallow') && !_all('allow');

  bool _all(String key) =>
      rules.contains((key, '/')) || rules.contains((key, '/*'));
}

(String, String)? _pair(String line) {
  final at = line.indexOf(':');
  if (at < 0) return null;
  final key = pythonStrip(line.substring(0, at)).toLowerCase();
  return (key, pythonStrip(line.substring(at + 1)));
}

/// The groups of a robots.txt (RFC 9309).
List<RobotsGroup> parseRobots(String text) {
  final groups = <RobotsGroup>[];
  for (final line in pythonSplitLines(text)) {
    switch (_pair(line.split('#').first)) {
      case ('user-agent', final agent):
        // User-agent lines in a row share one group.
        if (groups.isEmpty || groups.last.rules.isNotEmpty) {
          groups.add(RobotsGroup());
        }
        groups.last.agents.add(agent.toLowerCase());
      case (('allow' || 'disallow') && final key, final path)
          when groups.isNotEmpty:
        groups.last.rules.add((key, path));
    }
  }
  return groups;
}

/// Every `Sitemap:` address in a robots.txt.
List<String> robotsSitemaps(String text) => [
  for (final line in pythonSplitLines(text))
    if (_pair(line) case ('sitemap', final url) when url.isNotEmpty) url,
];

final RegExp _declared = RegExp(
  r'''^<\?xml[^>]*?encoding[ \t\r\n]*=[ \t\r\n]*["']([A-Za-z0-9._-]+)["']''',
);
final RegExp _declaration = RegExp(
  r'''^<\?xml\s+version\s*=\s*(["'])1\.[0-9]+\1(\s+encoding\s*=\s*(["'])[A-Za-z][\w.-]*\3)?(\s+standalone\s*=\s*(["'])(yes|no)\5)?\s*\?>''',
);
// Comments, CDATA and instructions (group 1), or a tag with its attributes.
final RegExp _markup = RegExp(
  r'''(<!--.*?-->|<!\[CDATA\[.*?\]\]>|<\?.*?\?>)|<(?:[^<>"']|"[^"]*"|'[^']*')*>''',
  dotAll: true,
);
final RegExp _tag = RegExp(
  r'''^<(?:!|/?[^\s/>]+(?:\s+[^\s=<>"'/]+\s*=\s*(?:"[^"]*"|'[^']*'))*\s*/?>$)''',
);
final RegExp _bareAmpersand = RegExp(
  '&(?!(?:amp|lt|gt|quot|apos|#[0-9]+|#x[0-9a-fA-F]+);)',
);
final RegExp _notSpace = RegExp(r'[^ \t\r\n]');
final RegExp _control = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]');

String _xmlText(List<int> bytes) {
  final start = latin1.decode(bytes.take(200).toList());
  return switch (_declared.firstMatch(start)?[1]?.toLowerCase()) {
    'iso-8859-1' || 'latin-1' => latin1.decode(bytes),
    'us-ascii' => ascii.decode(bytes),
    _ => utf8.decode(bytes),
  };
}

/// Mistakes that the XML package lets pass and Python's parser does not.
void _refuseLoose(String text) {
  if (text.indexOf('<?xml ') > 0) {
    throw const FormatException('XML declaration not at the start');
  }
  if (text.startsWith('<?xml ') && !_declaration.hasMatch(text)) {
    throw const FormatException('bad XML declaration');
  }
  if (_control.hasMatch(text)) {
    throw const FormatException('control character');
  }
  final markup = text.replaceAllMapped(_markup, (match) {
    if (match[1] != null) return '';
    if (match[0]!.lastIndexOf('<') > 0) {
      throw const FormatException('< in an attribute');
    }
    if (!_tag.hasMatch(match[0]!)) throw const FormatException('bad tag');
    return match[0]!;
  });
  if (_bareAmpersand.hasMatch(markup)) {
    throw const FormatException('undefined entity or bare &');
  }
  if (markup.replaceAll(_markup, '').contains(']]>')) {
    throw const FormatException(']]> in text');
  }
}

/// The kind of a sitemap (`urlset` or `sitemapindex`) and its `<loc>` values.
///
/// Throws a [FormatException] for anything that is no sitemap.
(String, List<String>) parseSitemap(List<int> body) {
  String? kind;
  final locs = <StringBuffer>[];
  // The text of each open element up to its first child; null after that.
  final open = <StringBuffer>[];
  final closed = <StringBuffer>{};
  void add(String text) {
    if (open.isEmpty) {
      if (_notSpace.hasMatch(text)) {
        throw const FormatException('text outside the root element');
      }
    } else if (!closed.contains(open.last)) {
      open.last.write(text);
    }
  }

  try {
    final text = _xmlText(body);
    _refuseLoose(text);
    final events = parseEvents(
      text,
      validateNesting: true,
      validateNamespace: true,
      validateAttributes: true,
      validateDocument: true,
    );
    for (final event in events) {
      switch (event) {
        case XmlStartElementEvent():
          kind ??= event.localName;
          if (open.isNotEmpty) closed.add(open.last);
          open.add(StringBuffer());
          if (event.localName == 'loc') locs.add(open.last);
          if (event.isSelfClosing) open.removeLast();
        case XmlEndElementEvent():
          open.removeLast();
        case XmlTextEvent(:final value) || XmlCDATAEvent(:final value):
          add(value);
      }
    }
  } on FormatException catch (error) {
    throw FormatException('not XML: ${error.message}');
  }
  if (kind != 'urlset' && kind != 'sitemapindex') {
    throw FormatException(
      'root element <$kind> is not <urlset>/<sitemapindex>',
    );
  }
  final urls = locs.map((loc) => pythonStrip(loc.toString()));
  return (kind!, [...urls.where((url) => url.isNotEmpty)]);
}

/// What is wrong with the shape of an llms.txt: a title, a summary, link lists.
List<String> llmsProblems(String text) {
  if (looksLikeHtml(text)) {
    return ['body is an HTML page, not llms.txt markdown'];
  }
  final lines = [
    for (final line in pythonSplitLines(text))
      if (pythonStrip(line).isNotEmpty) line,
  ];
  final lists = lines.skipWhile((line) => !line.startsWith('## '));
  return [
    if (lines.isEmpty || !_title.hasMatch(lines.first))
      "first line must be an H1 title ('# Name')",
    if (!lines.take(4).any((line) => line.startsWith('>')))
      "missing blockquote summary ('> ...') after the H1",
    if (!lists.any(_linkItem.hasMatch))
      "no '## Section' with a '- [name](url): notes' link list",
  ];
}

/// Every address in the link lists of an llms.txt.
List<String> llmsLinks(String text) => [
  for (final line in pythonSplitLines(text)) ?_linkItem.firstMatch(line)?[1],
];

/// What is wrong with an AI Catalog.
List<String> catalogProblems(Object? catalog) {
  if (catalog is! Map) return ['top level must be a JSON object'];
  final version = catalog['specVersion'];
  final host = catalog['host'];
  final entries = catalog['entries'];
  return [
    if (version is! String)
      'missing string specVersion'
    else if (!_version.hasMatch(version))
      "specVersion ${pythonReprOf(version)} is not 'Major.Minor'",
    if (host != null && !(host is Map && host['displayName'] is String))
      'host.displayName (string) is required when host is present',
    if (entries is! List)
      'missing entries array'
    else
      for (final (i, entry) in entries.indexed)
        for (final problem in _entryProblems(entry)) 'entries[$i]: $problem',
  ];
}

List<String> _entryProblems(Object? entry) {
  if (entry is! Map) return ['must be an object'];
  return [
    for (final key in const ['identifier', 'type'])
      if (entry[key] is! String) 'missing string $key',
    if (entry.containsKey('url') == entry.containsKey('data'))
      'must carry exactly one of url/data',
  ];
}

/// The text under [key] in every entry of an AI Catalog that has one.
List<String> catalogValues(Object? catalog, String key) => [
  if (catalog case {'entries': final List<Object?> entries})
    for (final entry in entries)
      if (entry is Map)
        if (entry[key] case final String value) value,
];

/// How many code fences open without a language.
int untaggedFences(String text) {
  var count = 0;
  var open = '';
  for (final line in pythonSplitLines(text)) {
    final match = _fence.firstMatch(line);
    if (match == null) continue;
    final (marker, bare) = (match[1]!, match[2]!.isEmpty);
    if (open.isEmpty) {
      open = marker;
      if (bare) count++;
    } else if (bare && marker.startsWith(open)) {
      open = '';
    }
  }
  return count;
}
