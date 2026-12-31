import 'dart:convert';

final RegExp _leading = RegExp(r'^[\x00-\x20]+');
final RegExp _unsafe = RegExp(r'[\t\r\n]');
final RegExp _scheme = RegExp('^([a-zA-Z][a-zA-Z0-9+.-]*):');
final RegExp _hostEnd = RegExp('[/?#]');
final RegExp _pathEnd = RegExp('[?#]');
final RegExp _escapes = RegExp('(?:%[0-9a-fA-F]{2})+');

/// A URL cut into parts as Python's `urlsplit` does it.
///
/// Dart's [Uri] throws on odd links and rewrites their escapes. A checker has
/// to take links as the page has them.
class SplitUrl {
  /// Cuts [url]; the query and the fragment are dropped.
  factory SplitUrl(String url) {
    var rest = url.replaceFirst(_leading, '').replaceAll(_unsafe, '');
    var scheme = '';
    if (_scheme.firstMatch(rest) case final match?) {
      scheme = match[1]!.toLowerCase();
      rest = rest.substring(match.end);
    }
    String? host;
    if (rest.startsWith('//')) {
      final end = rest.indexOf(_hostEnd, 2);
      host = rest.substring(2, end < 0 ? rest.length : end);
      rest = end < 0 ? '' : rest.substring(end);
    }
    return SplitUrl._(scheme, host ?? '', rest.split(_pathEnd).first);
  }

  const SplitUrl._(this.scheme, this.host, this.path);

  /// `https`, or empty.
  final String scheme;

  /// Host and port as written, or empty.
  final String host;

  /// The path as written, or empty.
  final String path;

  /// `https://host`.
  String get origin => '$scheme://$host';

  /// Where [link] leads from this page.
  SplitUrl join(String link) {
    if (link.isEmpty) return this;
    final to = SplitUrl(link);
    final target = to.scheme.isEmpty ? scheme : to.scheme;
    if (target != scheme) return to;
    if (to.host.isNotEmpty) return SplitUrl._(scheme, to.host, to.path);
    return SplitUrl._(scheme, host, to.path.isEmpty ? path : _resolve(to.path));
  }

  String _resolve(String link) {
    var segments = link.split('/');
    if (!link.startsWith('/')) {
      final base = path.split('/');
      if (base.last.isNotEmpty) base.removeLast();
      segments = [...base, ...segments];
      segments = [
        segments.first,
        ...segments
            .sublist(1, segments.length - 1)
            .where((segment) => segment.isNotEmpty),
        segments.last,
      ];
    }
    final out = <String>[];
    for (final segment in segments) {
      if (segment == '..') {
        if (out.isNotEmpty) out.removeLast();
      } else if (segment != '.') {
        out.add(segment);
      }
    }
    if (segments.last == '.' || segments.last == '..') out.add('');
    final joined = out.join('/');
    return joined.startsWith('/') ? joined : '/$joined';
  }
}

/// Python's `unquote`: escapes that are no UTF-8 become U+FFFD, and a `%`
/// without two hex digits stays.
String unquote(String text) => text.replaceAllMapped(_escapes, (match) {
  final bytes = [
    for (final hex in match[0]!.split('%').skip(1)) int.parse(hex, radix: 16),
  ];
  return utf8.decode(bytes, allowMalformed: true);
});
