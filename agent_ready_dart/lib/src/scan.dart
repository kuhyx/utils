import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:python_compat/python_compat.dart';

const Set<String> _hidden = {
  'script', 'style', 'svg', 'head', 'title', //
};

final RegExp _language = RegExp(
  '(?<![$pythonWordClass])(?:language|lang)-[^$pythonSpaceClass]',
  unicode: true,
);
final RegExp _spaces = RegExp('[$pythonSpaceClass]+');

// The parser does not know <template>, and reads <noscript> as text, as a
// browser with JavaScript does. Both become a tag that it does close at its end
// tag, whatever is left open inside. An <object> also closes a <div> in it, but
// not another <object>, so the two need different tags.
final RegExp _unseen = RegExp(
  r'<(/?)(template|noscript)(?=[\s/>])',
  caseSensitive: false,
);
const String _marker = 'data-unseen';

/// One `<link>` with an address.
typedef HeadLink = ({Set<String> rels, String type, String href});

/// What an agent that runs no JavaScript sees in a page.
class PageScan {
  /// Scans the page [source]; an empty one has nothing.
  PageScan([String source = '']) {
    if (source.isNotEmpty) {
      final known = source.replaceAllMapped(_unseen, (match) {
        final isTemplate = match[2]!.toLowerCase() == 'template';
        return '<${match[1]}${isTemplate ? 'object' : 'div'} $_marker';
      });
      _children(html.parse(known), hidden: false);
    }
    text = pythonStrip(_text.join(' ').replaceAll(_spaces, ' '));
  }

  /// The visible text, with single spaces.
  late final String text;

  /// Every `<link>`.
  final List<HeadLink> links = [];

  /// The address of every `<a>`.
  final List<String> anchors = [];

  /// The address of every script.
  final List<String> scripts = [];

  /// JSON-LD blocks that parse and have a context.
  int goodData = 0;

  /// The other JSON-LD blocks.
  int badData = 0;

  /// Code blocks: `<pre>` with `<code>` in it.
  int codeBlocks = 0;

  /// Code blocks that do not name their language.
  int untaggedCode = 0;

  final List<String> _text = [];

  /// The first link with [rel], and with [type] if given.
  String? linkHref(String rel, [String? type]) => links
      .where((l) => l.rels.contains(rel) && (type == null || l.type == type))
      .firstOrNull
      ?.href;

  void _children(Node node, {required bool hidden}) {
    for (final child in node.nodes) {
      if (child is Text) {
        if (!hidden) _text.add(child.data);
      } else if (child is Element) {
        _element(child, hidden: hidden);
      }
    }
  }

  void _element(Element element, {required bool hidden}) {
    final href = element.attributes['href'] ?? '';
    switch (element.localName) {
      case 'link' when href.isNotEmpty:
        links.add((
          rels: {
            ...(element.attributes['rel'] ?? '').toLowerCase().split(_spaces),
          },
          type: (element.attributes['type'] ?? '').toLowerCase(),
          href: href,
        ));
      case 'a' when href.isNotEmpty:
        anchors.add(href);
      case 'script':
        _script(element);
      case 'pre':
        if (_codeOf(element) case final code?) {
          codeBlocks++;
          if (!_tagged(element) && !_tagged(code)) untaggedCode++;
        }
    }
    final hides =
        _hidden.contains(element.localName) ||
        element.attributes.containsKey(_marker);
    _children(element, hidden: hidden || hides);
  }

  /// The first `<code>` of [pre] that is not in another `<pre>` inside it.
  static Element? _codeOf(Element pre) {
    for (final child in pre.children) {
      if (child.localName == 'pre') continue;
      if (child.localName == 'code') return child;
      if (_codeOf(child) case final code?) return code;
    }
    return null;
  }

  static bool _tagged(Element element) =>
      _language.hasMatch(element.attributes['class'] ?? '') ||
      (element.attributes['data-language'] ?? '').isNotEmpty ||
      (element.attributes['data-lang'] ?? '').isNotEmpty;

  void _script(Element element) {
    final source = element.attributes['src'] ?? '';
    if (source.isNotEmpty) scripts.add(source);
    final type = (element.attributes['type'] ?? '').toLowerCase();
    if (type != 'application/ld+json') return;
    _hasContext(element.text) ? goodData++ : badData++;
  }

  static bool _hasContext(String raw) {
    try {
      final data = pythonJsonDecode(raw);
      final nodes = data is List ? data : [data];
      return nodes.isNotEmpty &&
          nodes.every(
            (node) =>
                node is Map &&
                (node.containsKey('@context') || node.containsKey('@graph')),
          );
    } on FormatException {
      return false;
    }
  }
}
