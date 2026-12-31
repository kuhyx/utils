import 'dart:convert';

/// Writes [value] as `json.dumps(value, ...)` does, pure ASCII.
///
/// [compact] is `separators=(",", ":")`; [indent] is Python's `indent`.
/// Takes what `pythonJsonDecode` gives: null, bool, int, [BigInt], double,
/// String, List and Map with String keys. Anything else throws an
/// [ArgumentError].
String pythonJsonEncode(
  Object? value, {
  bool sortKeys = false,
  bool compact = false,
  int? indent,
}) {
  final out = StringBuffer();
  final colon = compact ? ':' : ': ';
  final comma = compact || indent != null ? ',' : ', ';

  void items(
    String open,
    String close,
    int depth,
    Iterable<void Function()> writers,
  ) {
    out.write(open);
    var first = true;
    for (final write in writers) {
      if (!first) out.write(comma);
      first = false;
      if (indent != null) out.write('\n${' ' * (indent * (depth + 1))}');
      write();
    }
    if (!first && indent != null) out.write('\n${' ' * (indent * depth)}');
    out.write(close);
  }

  void write(Object? node, int depth) {
    switch (node) {
      case null || bool() || int() || BigInt():
        out.write(node);
      case double():
        out.write(pythonFloat(node));
      case String():
        out.write(_quote(node));
      case List<Object?>():
        items('[', ']', depth, [
          for (final item in node) () => write(item, depth + 1),
        ]);
      case Map<String, Object?>():
        final keys = node.keys.toList();
        if (sortKeys) keys.sort(_byCodePoint);
        items('{', '}', depth, [
          for (final key in keys)
            () {
              out
                ..write(_quote(key))
                ..write(colon);
              write(node[key], depth + 1);
            },
        ]);
      default:
        throw ArgumentError.value(node, 'value', 'has no JSON form');
    }
  }

  write(value, 0);
  return out.toString();
}

/// [value] as Python's `json.dumps` writes a float: `1e-05`, `1e+16`, `NaN`.
String pythonFloat(double value) {
  if (!value.isFinite) return '$value';
  // The shortest digits are the same in both; only the layout differs.
  final parts = value.abs().toStringAsExponential().split('e');
  final digits = parts[0].replaceFirst('.', '');
  final exponent = int.parse(parts[1]);
  final sign = value.isNegative ? '-' : '';
  if (exponent < -4 || exponent >= 16) {
    final power = '${exponent.abs()}'.padLeft(2, '0');
    return '$sign${parts[0]}e${exponent < 0 ? '-' : '+'}$power';
  }
  if (exponent < 0) return '${sign}0.${'0' * (-exponent - 1)}$digits';
  final padded = digits.padRight(exponent + 2, '0');
  return '$sign${padded.substring(0, exponent + 1)}'
      '.${padded.substring(exponent + 1)}';
}

/// Python sorts by code point; Dart's `compareTo` goes by UTF-16 unit.
int _byCodePoint(String a, String b) {
  final (left, right) = (a.runes.iterator, b.runes.iterator);
  while (true) {
    final (more, other) = (left.moveNext(), right.moveNext());
    if (!more || !other) return more ? 1 : (other ? -1 : 0);
    if (left.current != right.current) return left.current - right.current;
  }
}

String _quote(String text) => jsonEncode(text).replaceAllMapped(
  RegExp(r'[^\x00-\x7e]'),
  (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
);
