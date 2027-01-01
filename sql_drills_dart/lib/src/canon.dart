import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/dialect.dart';
import 'package:sql_drills/src/model.dart';
import 'package:sql_drills/src/normalize.dart';

final RegExp _number = RegExp(
  r'^([+-]?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$',
);
const Map<String, String> _bools = {'true': '1', 'false': '0'};
const Map<String, String> _shortBools = {'t': '1', 'f': '0'};

/// As many digits as Python's `decimal` keeps.
const int _precision = 28;

/// No database prints a number this long; its text is compared as it is.
const int _longest = 999999;

/// The value of a cell, whatever its format: NULL in any case, `0.50` is `0.5`,
/// a boolean is 1 or 0 (PostgreSQL prints `t` and `f`).
String canonicalCell(String cell, Dialect dialect) {
  final text = stripRight(cell);
  final low = text.toLowerCase();
  if (low == 'null') return 'NULL';
  final truth =
      _bools[low] ?? (dialect == Dialect.postgresql ? _shortBools[low] : null);
  return truth ?? _plainNumber(text) ?? text;
}

/// The number without an exponent and without needless zeros.
String? _plainNumber(String text) {
  final found = _number.firstMatch(text);
  if (found == null) return null;
  final fraction = found[3] ?? '';
  final exponent = int.tryParse(found[4] ?? '0');
  var digits = '${found[2]}$fraction'.replaceFirst(RegExp('^0+'), '');
  if (digits.isEmpty) return '0';
  if (exponent == null || exponent.abs() > _longest) return null;
  var shift = exponent - fraction.length;
  if (digits.length > _precision) {
    shift += digits.length - _precision;
    digits = _rounded(digits);
  }
  final kept = digits.replaceFirst(RegExp(r'0+$'), '');
  shift += digits.length - kept.length;
  final sign = found[1] == '-' ? '-' : '';
  if (shift >= 0) return '$sign$kept${'0' * shift}';
  final whole = kept.padLeft(1 - shift, '0');
  final point = whole.length + shift;
  return '$sign${whole.substring(0, point)}.${whole.substring(point)}';
}

/// The first digits; a half goes to the even neighbour, as in `decimal`.
String _rounded(String digits) {
  final kept = BigInt.parse(digits.substring(0, _precision));
  final rest = digits.substring(_precision);
  final half = '5'.padRight(rest.length, '0').compareTo(rest);
  final up = half < 0 || (half == 0 && kept.isOdd);
  return '${up ? kept + BigInt.one : kept}';
}

/// Compares values, not formatting; names of columns are not judged.
///
/// Without [ordered] both sides are sorted first, so the rows of the cell
/// differences count in the sorted order. With [subset] the expected rows are
/// only some of them.
Comparison compareResults(
  Rows expected,
  Rows actual,
  Dialect dialect, {
  required bool ordered,
  bool subset = false,
}) {
  Rows canonical(Rows rows) {
    final out = [
      for (final row in rows)
        [for (final cell in row) canonicalCell(cell, dialect)],
    ];
    return ordered ? out : (out..sort(_byCells));
  }

  final got = compareRows(canonical(expected), canonical(actual));
  if (!subset) return got;
  return Comparison(
    match: got.missingRows.isEmpty,
    cellDiff: got.missingRows.isEmpty ? const [] : got.cellDiff,
    missingRows: got.missingRows,
  );
}

int _byCells(List<String> a, List<String> b) {
  for (var at = 0; at < a.length && at < b.length; at++) {
    final order = compareByCodePoint(a[at], b[at]);
    if (order != 0) return order;
  }
  return a.length - b.length;
}
