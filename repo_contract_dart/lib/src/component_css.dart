import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/looks.dart';

final RegExp _control = pythonRegExp(
  r'(?:^|[\s>+~(])(?:(?:button|input|select|textarea|dialog|progress|table'
  r'|summary|pre|kbd|blockquote)(?![\w-])|\.(?:btn(?:-\w+)?|icon-btn|fab|chip|card|banner|badge|pill|toast|bottom-bar|side-bar|list-row|segmented|tabs|menu|sheet|dialog|field|spinner|tap|photo|viewer|drop-zone|well|dot|quote|bar|tooltip|stepper|empty)(?![\w-]))[^\s>+~]*$',
);
final RegExp _looks = pythonRegExp(
  r'(?:^|;)\s*(?:background(?:-color)?|color|border(?:-(?:color|radius'
  r'|style|width))?|box-shadow|font(?:-(?:size|family|weight))?|cursor)\s*:',
);
final RegExp _corner = pythonRegExp(
  r'(?:^|;)\s*border(?:-\w+)*-radius\s*:(?!\s*(?:0(?:px)?|none|transparent'
  r'|inherit|unset|initial)\s*(?:!important\s*)?(?:;|$))',
);
final RegExp _box = pythonRegExp(
  r'(?:^|;)\s*(?:background(?:-color)?|border(?:-(?:color|style'
  r'|width))?)\s*:(?!\s*(?:0(?:px)?|none|transparent|inherit|unset|initial)\s*(?:!important\s*)?(?:;|$))',
);
final RegExp _shadow = pythonRegExp(
  r'(?:^|;)\s*box-shadow\s*:(?!\s*(?:0(?:px)?|none|transparent|inherit'
  r'|unset|initial)\s*(?:!important\s*)?(?:;|$))',
);
final RegExp _pointer = pythonRegExp(r'(?:^|;)\s*cursor\s*:\s*pointer');
final RegExp _rule = pythonRegExp(r'([^{};]+)\{([^{}]*)\}');
final RegExp _style = pythonRegExp(
  r'(<style\b[^>]*>)(.*?)</style>',
  dotAll: true,
);
final RegExp _tag = pythonRegExp(
  r'''<([a-z][\w-]*)\b((?:[^<>\"'{]|\"[^\"]*\"|'[^']*'|\{[^{}]*\})*)>''',
);
final RegExp _classes = pythonRegExp(
  r'''(?<![\w-])class(?:Name)?\s*=\s*(\"[^\"]*\"|'[^']*'|\{[^{}]*\})''',
);
final RegExp _inline = pythonRegExp(
  r'''(?<![\w-])style\s*=\s*(?:\"([^\"{]*)\"|'([^'{]*)')''',
);
final RegExp _word = pythonRegExp(r'(?<![\w-])[a-zA-Z][\w-]*');
final RegExp _isPart = pythonRegExp(
  r'(?:btn(?:-\w+)?|icon-btn|fab|chip|card|banner|badge|pill|toast'
  r'|bottom-bar|side-bar|list-row|segmented|tabs|menu|sheet|dialog|field|spinner|tap|photo|viewer|drop-zone|well|dot|quote|bar|tooltip|stepper|empty)$',
);
final RegExp _isTag = pythonRegExp(
  '(?:button|input|select|textarea|dialog|progress|table|summary'
  r'|pre|kbd|blockquote)$',
);
final RegExp _iconOnly = pythonRegExp(
  r'>\s*(?:<svg\b[^>]*>(?:(?!</?svg\b).)*</svg>'
  r'|<\w*Icon\b[^<>]*/>)\s*</(?:a|button)>',
  dotAll: true,
);
final RegExp _anyTag = pythonRegExp(
  r'''<(/?)([a-zA-Z][\w.-]*)((?:[^<>\"'{]|\"[^\"]*\"|'[^']*'|\{[^{}]*\})*)>''',
);
final RegExp _radio = pythonRegExp(
  r'''(?<![\w-])type\s*=\s*(?:\{\s*)?[\"']radio[\"']''',
);
final RegExp _switches = pythonRegExp(
  r'''(?<![\w-])role\s*=\s*(?:\{\s*)?[\"']switch[\"']''',
);
final RegExp _state = pythonRegExp(
  '(?:is-(?:on|info|success|warning|danger|hollow)|has-tone|on-image'
  '|sticky-head'
  r'|mono|actions|bare)$',
);

final RegExp _icon = pythonRegExp(r'btn(?:-|$)');
final RegExp _className = pythonRegExp(r'\.([\w-]+)');
final RegExp _space = pythonRegExp(r'\s+');
final RegExp _comments = pythonRegExp(r'/\*.*?\*/', dotAll: true);
final RegExp _notStyle = pythonRegExp(
  r'<script\b.*?</script>|<!--.*?-->',
  dotAll: true,
);
final RegExp _notMarkup = pythonRegExp(
  r'<(style|script)\b.*?</\1>|<!--.*?-->',
  dotAll: true,
);
final RegExp _visible = RegExp(r'[^\n]');

/// Tags that hold nothing.
const Set<String> _void = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', //
  'meta', 'source', 'track', 'wbr',
};

/// Parts that kuhy took out: no banner (2026-12-30), no top bar on any page
/// (2026-12-31).
const Map<String, String> _gone = {
  'banner': '.card with a .list-row, .toast',
  'top-bar': '.page-actions, .tabs',
};

/// The text without these matches; each keeps its length and its lines.
String _blank(String text, RegExp pattern) =>
    text.replaceAllMapped(pattern, (m) => m[0]!.replaceAll(_visible, ' '));

/// The selectors of a rule: split at each comma that no bracket holds.
List<String> _picks(String selector) {
  final picks = <String>[];
  var (depth, start) = (0, 0);
  for (var at = 0; at < selector.length; at++) {
    switch (selector[at]) {
      case '(' || '[':
        depth++;
      case ')' || ']':
        depth--;
      case ',' when depth == 0:
        picks.add(selector.substring(start, at));
        start = at + 1;
    }
  }
  picks.add(selector.substring(start));
  return picks.map(pythonStrip).toList();
}

String? _look(String body) {
  if (_corner.hasMatch(body) && _box.hasMatch(body)) {
    return 'is a box of its own (.card, .pill, .well)';
  }
  if (_shadow.hasMatch(body)) return 'casts a shadow';
  return _pointer.hasMatch(body)
      ? 'is a homemade button (.tap, <button>)'
      : null;
}

bool _part(String name) => _isPart.matchAsPrefix(name) != null;
bool _tagPart(String name) => _isTag.matchAsPrefix(name) != null;

Iterable<String> _words(String text) =>
    _word.allMatches(text).map((m) => m[0]!);

/// The names in the classes of a tag with these attributes.
Set<String> _names(String attributes) => {
  for (final value in _classes.allMatches(attributes)) ..._words(value[1]!),
};

/// The page's own classes that sit on a shared part.
Set<String> companions(String page) => {
  for (final tag in _tag.allMatches(page))
    for (final value in _classes.allMatches(tag[2]!))
      if (_words(value[1]!).toSet() case final names
          when _tagPart(tag[1]!) || names.any(_part))
        for (final name in names)
          if (!_part(name) && _state.matchAsPrefix(name) == null) name,
};

/// Whether the tag is the button for words: by a class, or a `<button>` that
/// is no other part.
bool _hasWords(String tag, Set<String> names) {
  final parts = names.where(_part).toSet();
  return !parts.contains('icon-btn') &&
      (parts.any((name) => _icon.matchAsPrefix(name) != null) ||
          (tag == 'button' && parts.isEmpty));
}

/// Where a radio is on show. In a chip or a segment it does the work and is
/// not seen; elsewhere it is a checkbox.
List<int> _radios(String markup) {
  final found = <int>[];
  final around = <(String, Set<String>)>[];
  for (final tag in _anyTag.allMatches(markup)) {
    final (name, rest) = (tag[2]!, tag[3]!);
    if (tag[1]!.isNotEmpty) {
      final last = around.lastIndexWhere((open) => open.$1 == name);
      if (last >= 0) around.removeRange(last, around.length);
    } else if (name == 'input' && _radio.hasMatch(rest)) {
      final hidden = around.any(
        (open) => open.$2.contains('chip') || open.$2.contains('segmented'),
      );
      if (!hidden) found.add(tag.start);
    } else if (!_void.contains(name) && !rest.endsWith('/')) {
      around.add((name, _names(rest)));
    }
  }
  return found;
}

/// Line and selector of each rule that draws what a page may not draw by
/// itself (kuhy, 2026-12-25); [beside]: classes that sit on shared parts.
///
/// The page places the shared parts (margin, grid, width). A rule that gives a
/// part a look, or that draws a box of its own, is a second look for the same
/// thing.
List<Look> cssLooks(String text, [Set<String> beside = const {}]) {
  bool restyled(String pick) {
    if (_control.hasMatch(pick)) return true;
    final last = pick.split(_space).last;
    return _className.allMatches(last).any((m) => beside.contains(m[1]));
  }

  final bare = _blank(text, _comments);
  final line = lineCounter(bare);
  final found = <Look>[];
  for (final rule in _rule.allMatches(bare)) {
    final (selector, body) = (rule[1]!, rule[2]!);
    final picks = _picks(selector);
    final part = picks.where(restyled).firstOrNull;
    final kind = part != null && _looks.hasMatch(body)
        ? 'restyles a shared part'
        : _look(body);
    if (kind == null) continue;
    final blank = _space.matchAsPrefix(selector)?.end ?? 0;
    found.add((line(rule.start + blank), '`${part ?? picks.first}` $kind'));
  }
  return found;
}

/// The same for the `<style>` blocks and the `style=""` of a page or a
/// component.
List<Look> pageLooks(String text, [Set<String> beside = const {}]) {
  final markup = _blank(text, _notMarkup);
  final line = lineCounter(text);
  final found = <Look>[
    for (final block in _style.allMatches(_blank(text, _notStyle)))
      for (final (row, look) in cssLooks(block[2]!, beside))
        (line(block.start + block[1]!.length) - 1 + row, look),
    for (final at in _radios(markup))
      (line(at), 'a radio (<input type="checkbox">, .chip, .segmented)'),
  ];
  for (final tag in _tag.allMatches(markup)) {
    final (name, attributes) = (tag[1]!, tag[2]!);
    final names = _names(attributes);
    void add(String kind) => found.add((line(tag.start), kind));
    if (_switches.hasMatch(attributes)) {
      add('a switch on <$name> (a checkbox without role)');
    }
    for (final MapEntry(key: gone, value: instead) in _gone.entries) {
      if (names.contains(gone)) add('a $gone on <$name> ($instead)');
    }
    if (_hasWords(name, names) &&
        _iconOnly.matchAsPrefix(markup, tag.end - 1) != null) {
      add('<$name> with only an icon (.icon-btn)');
    }
    for (final style in _inline.allMatches(attributes)) {
      final body = style[1] ?? style[2] ?? '';
      final shared = _tagPart(name) || names.any(_part);
      final kind = shared && _looks.hasMatch(body)
          ? 'restyles a shared part'
          : _look(body);
      if (kind != null) add('style on <$name> $kind');
    }
  }
  return sortedLooks(found);
}
