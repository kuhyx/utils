import 'package:repo_contract/src/python/node.dart';

const Map<String, String> _simple = {
  '\n': '', r'\': r'\', "'": "'", '"': '"', 'a': '\x07', 'b': '\b', //
  'f': '\f', 'n': '\n', 'r': '\r', 't': '\t', 'v': '\v',
};
final RegExp _escape = RegExp(
  r'\\(?:([0-7]{1,3})|x([0-9a-fA-F]{2})|u([0-9a-fA-F]{4})'
  r'|U([0-9a-fA-F]{8})|(N)\{[^{}]+\}|([^]))',
);

/// The text that [body] of a string literal stands for.
///
/// A character asked for by its name (`\N{DASH}`) becomes U+FFFD: Dart has no
/// list of the names.
String unescaped(String body, int line, {bool bytes = false}) {
  if (!body.contains(r'\')) return body;
  return body.replaceAllMapped(_escape, (match) {
    if (match[1] case final octal?) {
      final code = int.parse(octal, radix: 8);
      return String.fromCharCode(bytes ? code & 0xff : code);
    }
    if (match[2] case final hex?) {
      return String.fromCharCode(int.parse(hex, radix: 16));
    }
    if (bytes) {
      if (match[6] == 'x') throw PySyntaxError(r'invalid \x escape', line);
      return _simple[match[6]] ?? match[0]!;
    }
    if (match[3] ?? match[4] case final hex?) {
      final code = int.parse(hex, radix: 16);
      if (code > 0x10ffff) throw PySyntaxError('illegal character', line);
      return String.fromCharCode(code);
    }
    if (match[5] != null) return '\u{fffd}';
    if ('xuUN'.contains(match[6]!)) {
      throw PySyntaxError('truncated escape', line);
    }
    return _simple[match[6]] ?? match[0]!;
  });
}
