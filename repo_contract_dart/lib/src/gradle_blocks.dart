import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/order.dart';

const Set<String> _variantParents = {'buildTypes', 'productFlavors'};
const String _s = '[$pythonSpaceClass]';
const String _w = '[$pythonWordClass]';
final RegExp _named = RegExp(
  '(?:create|getByName|register|maybeCreate|named)$_s*(?:<[^>]*>)?$_s*'
  '\\($_s*["\']([^"\']+)["\']$_s*\\)$_s*\$',
);
final RegExp _ident = RegExp('([A-Za-z_]$_w*)$_s*\$', unicode: true);
final RegExp _suffix = RegExp(
  '(?<!$_w)applicationIdSuffix(?!$_w)',
  unicode: true,
);
final RegExp _map = RegExp(
  'manifestPlaceholders$_s*(?:\\+=|=|\\.$_s*putAll$_s*\\()$_s*'
  '(?:mutableMapOf|mapOf|hashMapOf)?$_s*[\\[(]([^\\])]*)[\\])]',
);

/// One `{ ... }` of a gradle script.
class Block {
  /// A block that starts at [start] and has [body] as its own text.
  const Block(this.path, this.start, this.body);

  /// The headers around it, its own last: `create("sandbox")` is `sandbox`.
  final List<String> path;

  /// Where its `{` is, in the text without comments.
  final int start;

  /// Its text, without the blocks in it.
  final String body;

  /// The build type or flavor that it configures; null for another block.
  String? get variant =>
      path.length >= 2 && _variantParents.contains(path[path.length - 2])
      ? path.last
      : null;

  /// Its name for a reader: `productFlavors.sandbox`, `defaultConfig`.
  String get where {
    if (path.isEmpty) return 'top level';
    if (variant?.isNotEmpty ?? false) {
      return '${path[path.length - 2]}.$variant';
    }
    return path.last == 'defaultConfig' ? 'defaultConfig' : path.join('.');
  }

  /// Whether it is a variant that sets applicationIdSuffix.
  bool get isSuffixed => variant != null && _suffix.hasMatch(body);
}

/// Just past the string that opens at [at]; the end if it never closes.
int _stringEnd(String text, int at) {
  final quote = text.startsWith('"""', at) ? '"""' : text[at];
  var i = at + quote.length;
  while (i < text.length) {
    if (text[i] == r'\') {
      i += 2;
    } else if (text.startsWith(quote, i)) {
      return i + quote.length;
    } else {
      i++;
    }
  }
  return text.length;
}

bool _isQuote(String letter) => letter == '"' || letter == "'";

/// [text] without comments; strings stay as they are.
String stripComments(String text) {
  final out = StringBuffer();
  var i = 0;
  while (i < text.length) {
    if (_isQuote(text[i])) {
      final end = _stringEnd(text, i);
      out.write(text.substring(i, end));
      i = end;
    } else if (text.startsWith('//', i)) {
      final end = text.indexOf('\n', i);
      i = end < 0 ? text.length : end;
    } else if (text.startsWith('/*', i)) {
      final end = text.indexOf('*/', i + 2);
      i = end < 0 ? text.length : end + 2;
    } else {
      out.write(text[i++]);
    }
  }
  return '$out';
}

/// The name of a block, from the [own] text before its `{`.
String _header(String own) {
  final tail = own.substring(own.lastIndexOf(RegExp(r'[\n;]')) + 1);
  final match = _named.firstMatch(tail) ?? _ident.firstMatch(tail);
  return match?[1] ?? '?';
}

/// Every block of a gradle script as it closes, the top level last.
List<Block> gradleBlocks(String text) {
  final clean = stripComments(text);
  final stack = [(<String>[], 0, StringBuffer())];
  final out = <Block>[];
  void close() {
    final (path, start, own) = stack.removeLast();
    out.add(Block(path, start, '$own'));
  }

  var i = 0;
  while (i < clean.length) {
    final letter = clean[i];
    final (path, _, own) = stack.last;
    if (_isQuote(letter)) {
      final end = _stringEnd(clean, i);
      own.write(clean.substring(i, end));
      i = end;
      continue;
    }
    if (letter == '{') {
      stack.add(([...path, _header('$own')], i, StringBuffer()));
    } else if (letter == '}') {
      if (stack.length > 1) {
        close();
        stack.last.$3.write('\n');
      }
    } else {
      own.write(letter);
    }
    i++;
  }
  while (stack.isNotEmpty) {
    close();
  }
  return out;
}

/// The variants that set applicationIdSuffix, sorted.
List<String> suffixedVariants(String text) => {
  for (final block in gradleBlocks(text))
    if (block.isSuffixed) block.variant!,
}.toList()..sort(compareByCodePoint);

/// The string that [text] starts with; null for anything else, so that the
/// caller fails instead of guessing.
String? _literal(String text) {
  if (text.isEmpty || !_isQuote(text[0])) return null;
  final end = text.indexOf(text[0], 1);
  if (end < 0) return null;
  final value = text.substring(1, end);
  return value.contains(r'$') || value.contains(r'\') ? null : value;
}

/// Where [body] sets the placeholder [key], and to which string.
List<(int, String?)> _values(String body, String key) {
  final k = RegExp.escape(key);
  final quoted = '([\'"])$k\\1';
  final pair = RegExp(
    '(?<!$_w)([\'"]?)$k\\1$_s*(?:to(?!$_w)|:)$_s*',
    unicode: true,
  );
  return [
    for (final pattern in [
      'manifestPlaceholders$_s*\\[$_s*$quoted$_s*\\]$_s*=$_s*',
      'manifestPlaceholders$_s*\\.$_s*put$_s*\\($_s*$quoted$_s*,$_s*',
      'manifestPlaceholders$_s*\\.$_s*$k$_s*=$_s*',
    ])
      for (final match in RegExp(pattern).allMatches(body))
        (match.start, _literal(body.substring(match.end))),
    for (final match in _map.allMatches(body))
      for (final own in pair.allMatches(match[1]!))
        (match.start, _literal(match[1]!.substring(own.end))),
  ];
}

/// The block and the string (null if it is none) of each time that [text] sets
/// the placeholder [key], in the order of the blocks.
///
/// [unsuffixedOnly] leaves out the variants that set applicationIdSuffix.
List<(String, String?)> placeholderValues(
  String text,
  String key, {
  bool unsuffixedOnly = false,
}) => [
  for (final block in sortedByNumber(gradleBlocks(text), (b) => b.start))
    if (!(unsuffixedOnly && block.isSuffixed))
      for (final (_, value) in sortedByNumber(
        _values(block.body, key),
        (item) => item.$1,
      ))
        (block.where, value),
];
