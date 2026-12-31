import 'package:dep_freshness/src/pep440.dart';
import 'package:dep_freshness/src/versions.dart';
import 'package:python_compat/python_compat.dart';

final RegExp _clauses = RegExp(
  r'(>=|<=|==|!=|\^|~>|~|>|<)?\s*([0-9][0-9A-Za-z.\-+*]*)',
);
final RegExp _floor = RegExp(
  r'^\s*(?:\^|~>|~|>=|==)?\s*([0-9][0-9A-Za-z.\-+]*)',
);
final RegExp _quotes = RegExp(r'^"+|"+$');
final RegExp _ticks = RegExp(r"^'+|'+$");

/// Where a caret ends: `^1.2.3` before 2.0.0, but `^0.2.1` before 0.3.0.
String _caretEnd(String bound) {
  final parts = [
    ...bound.split(RegExp(r'[.\-+]')).take(3).map(BigInt.tryParse).nonNulls,
    BigInt.zero, BigInt.zero, BigInt.zero, //
  ];
  if (parts[0] > BigInt.zero) return '${parts[0] + BigInt.one}.0.0';
  if (parts[1] > BigInt.zero) return '0.${parts[1] + BigInt.one}.0';
  return '0.0.${parts[2] + BigInt.one}';
}

bool _admits(String? operator, String bound, Version version) {
  final other = parseVersion(bound);
  if (other == null) return true;
  final order = version.compareTo(other);
  bool before(String end) => version.compareTo(parseVersion(end)!) < 0;
  return switch (operator) {
    '^' => order >= 0 && before(_caretEnd(bound)),
    '~' || '~>' =>
      order >= 0 && before('${other.major}.${other.minor + BigInt.one}.0'),
    '>=' => order >= 0,
    '<=' => order <= 0,
    '>' => order > 0,
    '<' => order < 0,
    '!=' => order != 0,
    _ => order == 0,
  };
}

/// Whether [candidate] falls inside [constraint].
bool satisfies(String constraint, String candidate) {
  final text = pythonStrip(
    constraint,
  ).replaceAll(_quotes, '').replaceAll(_ticks, '');
  if (const {'', 'any', '*', 'latest'}.contains(text.toLowerCase()))) {
    return true;
  }
  final version = parseVersion(candidate);
  return version == null ||
      _clauses.allMatches(text).every((m) => _admits(m[1], m[2]!, version));
}

/// The smallest version that [constraint] admits, when it states one.
String? lowerBound(String constraint) =>
    _floor.firstMatch(pythonStrip(constraint))?[1];
