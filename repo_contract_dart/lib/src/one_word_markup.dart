import 'dart:convert';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/one_word_code.dart';
import 'package:repo_contract/src/one_word_count.dart';
import 'package:repo_contract/src/text_split.dart';

final RegExp _drop = pythonRegExp(
  r'<!--.*?-->|\{/\*.*?\*/\}|<(script|style|svg|pre|code|title'
  r'|noscript)\b.*?</\1\s*>|\A---\n.*?\n---',
  dotAll: true,
  ignoreCase: true,
);
final RegExp _readerOnly = pythonRegExp(
  r'''<(\w+)\b[^<>]*\bclass(?:Name)?=["'][^"'<>]*\b(?:sr-only|visually-hidden)\b[^<>]*>.*?</\1\s*>''',
  dotAll: true,
);
final RegExp _inline = pythonRegExp(
  r'</?(?:b|i|em|strong|span|a|small|mark|u|br|kbd|sup|sub|wbr)\b[^<>]*>',
  ignoreCase: true,
);

/// Tabs, a status with its dot, and a name beside its live value are things of
/// their own, not one sentence.
final RegExp _apart = pythonRegExp(
  r'</a\s*>(?=\s*<a\b)|</span\s*>(?=\s*<span\b[^<>]*\b(?:pill|chip'
  r'|badge)\b|\s*<span\b[^<>]*>\s*<i\b[^<>]*\bdot\b'
  r'|\s*<span\b[^<>]*>\{[^{}]*\}[^<>\s]*</span)',
  ignoreCase: true,
);
final RegExp _text = pythonRegExp('>([^<>]+)(?=<)');
final RegExp _attribute = pythonRegExp(
  r'''\s(?:title|placeholder|data-tip|data-tooltip|label)=(["'])(.*?)\1''',
  dotAll: true,
);
final RegExp _android = pythonRegExp(
  r'\bandroid:(?:text|hint|title|summary|description'
  r'|label)\s*=\s*"(?!@)([^"]+)"',
);
final RegExp _string = pythonRegExp(
  r'<(?:string|item)\b([^>]*)>(.*?)</(?:string|item)>',
  dotAll: true,
);
final RegExp _holes = pythonRegExp(r'\$?\{[^{}]*\}|%\d*\$?[sdif@]');
final RegExp _scene = pythonRegExp(
  '^(?:text|tooltip_text|placeholder_text|dialog_text'
  r'|title)\s*=\s*"((?:[^"\\]|\\.)*)"',
  multiLine: true,
);
final RegExp _notify = pythonRegExp(
  r'^[^#\n]*?\bnotify-send\b((?:[^\n\\]|\\.)*)',
  dotAll: true,
  multiLine: true,
);
final RegExp _quoted = pythonRegExp(
  r"""(?<![=\w])"((?:[^"\\]|\\.)*)"|(?<![=\w])'([^']*)'""",
);
final RegExp _shellHoles = pythonRegExp(r'\$\([^()]*\)|\$\{[^{}]*\}|\$\w+|%\w');
final RegExp _codeLike = pythonRegExp(
  r'=>|&&|\|\||[;=]\s|\breturn\b|\)\s*[:?]|\)\.\w+\(|^\s*\{[^{}]*\?\s*$',
);
final RegExp _spokenKey = pythonRegExp(
  r'(?:^|[._])(?:labels?|a11y|aria|semantics?|errors?_?log)(?:$|[._A-Z])'
  '|[sS]emantic|[aA]11y',
);

String _blank(Match match) => '\n' * newlines(match[0]!, 0, match[0]!.length);

/// Each run of text between block tags, and each painted attribute.
List<Shown> markupTexts(String page) {
  final src = page
      .replaceAllMapped(_drop, _blank)
      .replaceAllMapped(_readerOnly, _blank);
  final flat = src
      .replaceAll(_apart, '</p>')
      .replaceAllMapped(_inline, (m) => ' ' * m[0]!.length);
  return [
    for (final hit in _attribute.allMatches(src))
      (
        line: newlines(src, 0, hit.end - 1 - hit[2]!.length) + 1,
        text: hit[2]!.replaceAll(_holes, hole),
      ),
    for (final hit in _text.allMatches(flat))
      if (hit[1]!.replaceAll(_holes, hole) case final text
          when pythonStrip(text).isNotEmpty && !_codeLike.hasMatch(text))
        (
          line:
              newlines(
                flat,
                0,
                hit.end - pythonStrip('${hit[1]}|').length + 1,
              ) +
              1,
          text: text,
        ),
  ];
}

/// Layout attributes and `strings.xml` entries.
List<Shown> androidTexts(String src) => [
  for (final hit in _android.allMatches(src))
    (line: newlines(src, 0, hit.start) + 1, text: hit[1]!),
  for (final hit in _string.allMatches(src))
    if (!_spokenKey.hasMatch(hit[1]!))
      (
        line: newlines(src, 0, hit.start) + 1,
        text: hit[2]!.replaceAll(_holes, hole),
      ),
];

/// The texts of a Godot scene.
List<Shown> sceneTexts(String src) => [
  for (final hit in _scene.allMatches(src))
    (
      line: newlines(src, 0, hit.start) + 1,
      text: hit[1]!.replaceAll(_holes, hole),
    ),
];

/// What a script says on the desktop: the quoted parts of a `notify-send`.
List<Shown> shellTexts(String src) => [
  for (final hit in _notify.allMatches(src))
    for (final part in _quoted.allMatches(hit[1]!))
      (
        line: newlines(src, 0, hit.start) + 1,
        text: (part[1] ?? part[2] ?? '').replaceAll(_shellHoles, hole),
      ),
];

/// Each value of an .arb or a locale JSON whose key is not for a screen
/// reader.
List<Shown> wordListTexts(String src) {
  final out = <Shown>[];
  void walk(Object? node, String key) {
    switch (node) {
      case final Map<String, Object?> map:
        for (final MapEntry(key: name, :value) in map.entries) {
          if (!name.startsWith('@')) {
            walk(value, key.isEmpty ? name : '$key.$name');
          }
        }
      case final List<Object?> list:
        for (final value in list) {
          walk(value, key);
        }
      case final String text when !_spokenKey.hasMatch(key):
        final at = src.indexOf(jsonEncode(text));
        out.add((
          line: newlines(src, 0, at < 0 ? 0 : at) + 1,
          text: text.replaceAll(_holes, hole),
        ));
    }
  }

  try {
    walk(pythonJsonDecode(src), '');
  } on FormatException {
    return [];
  }
  return out;
}
