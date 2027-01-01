/// Where a text stops being XML, as strict as Python's `xml.etree`.
library;

const String _start =
    r'A-Z_a-z\u{C0}-\u{D6}\u{D8}-\u{F6}\u{F8}-\u{2FF}\u{370}-\u{37D}'
    r'\u{37F}-\u{1FFF}\u{200C}\u{200D}\u{2070}-\u{218F}\u{2C00}-\u{2FEF}'
    r'\u{3001}-\u{D7FF}\u{F900}-\u{FDCF}\u{FDF0}-\u{FFFD}';
const String _name =
    '[$_start][$_start'
    r'\-.0-9\u{B7}\u{300}-\u{36F}\u{203F}\u{2040}]*';
const String _full = '$_name(?::$_name)?';
const String _s = r'[ \t\r\n]';
const String _entity =
    '&(?:(?:amp|lt|gt|quot|apos)|#([0-9]+)|#x([0-9a-fA-F]+));';
const String _value =
    '(?:"(?:[^<&"]|$_entity)*"'
    "|'(?:[^<&']|$_entity)*')";

final RegExp _declaration = RegExp(
  '<\\?xml$_s+version$_s*=$_s*(["\'])1\\.[0-9]+\\1'
  '(?:$_s+encoding$_s*=$_s*(["\'])[A-Za-z][A-Za-z0-9._-]*\\2)?'
  '(?:$_s+standalone$_s*=$_s*(["\'])(?:yes|no)\\3)?$_s*\\?>',
);
final RegExp _token = RegExp(
  '<$_full(?:$_s+$_full$_s*=$_s*$_value)*$_s*/?>'
  '|</$_full$_s*>'
  '|<!--(?:(?!--)[^])*-->'
  r'|<!\[CDATA\[(?:(?!\]\]>)[^])*\]\]>'
  '|<\\?(?![xX][mM][lL](?:$_s|\\?))$_name(?:$_s(?:(?!\\?>)[^])*)?\\?>'
  r'|<!DOCTYPE(?:[^\[>]|\[[^\]]*\])*>'
  '|$_entity'
  r'|(?:(?!\]\]>)[^<&])+',
  unicode: true,
);
final RegExp _blank = RegExp('^$_s*\$');
final RegExp _reference = RegExp(_entity);
final RegExp _control = RegExp(
  r'[\u{0}-\u{8}\u{B}\u{C}\u{E}-\u{1F}\u{FFFE}\u{FFFF}]',
  unicode: true,
);

bool _isCharacter(int? code) =>
    code != null &&
    (code == 9 ||
        code == 10 ||
        code == 13 ||
        (code >= 0x20 && code < 0xd800) ||
        (code >= 0xe000 && code < 0xfffe) ||
        (code >= 0x10000 && code <= 0x10ffff));

/// Where [text] stops being XML, as an offset; null if each of its parts is
/// right. The `xml` package forgives much that Android and Python refuse; that
/// tags match is left to it.
int? firstXmlError(String text) {
  final control = text.indexOf(_control);
  if (control >= 0) return control;
  var at = _declaration.matchAsPrefix(text)?.end ?? 0;
  var (depth, started) = (0, false);
  while (at < text.length) {
    final match = _token.matchAsPrefix(text, at);
    if (match == null) return at;
    final part = match[0]!;
    if (part.startsWith('</')) {
      depth--;
    } else if (part.startsWith('<') && !part.startsWith(RegExp('<[!?]'))) {
      if (started && depth == 0) return at;
      started = true;
      if (!part.endsWith('/>')) depth++;
    } else if (depth == 0 &&
        (!part.startsWith('<') || part.startsWith('<!['))) {
      if (!_blank.hasMatch(part)) return at;
    }
    if (!part.startsWith('<!') && !part.startsWith('<?')) {
      for (final reference in _reference.allMatches(part)) {
        final (decimal, hex) = (reference[1], reference[2]);
        if (decimal == null && hex == null) continue;
        final code = decimal == null
            ? int.tryParse(hex!, radix: 16)
            : int.tryParse(decimal);
        if (!_isCharacter(code)) return at + reference.start;
      }
    }
    at = match.end;
  }
  return null;
}
