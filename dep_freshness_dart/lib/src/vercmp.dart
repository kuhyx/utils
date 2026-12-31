import 'package:python_compat/python_compat.dart';

final RegExp _digit = RegExp('[0-9]');
final RegExp _letter = RegExp('[A-Za-z]');
final RegExp _separators = RegExp('[^0-9A-Za-z]*');
final RegExp _digits = RegExp('[0-9]*');
final RegExp _letters = RegExp('[A-Za-z]*');
final RegExp _zeros = RegExp('^0+');
final RegExp _epoch = RegExp('^([0-9]*):');

/// The sign of what pacman's `vercmp left right` prints.
///
/// Without a release number on one side, `1.0` equals `1.0-7`.
int vercmp(String left, String right) {
  if (left == right) return 0;
  final (mine, theirs) = (_evr(left), _evr(right));
  for (final (a, b) in [(mine.$1, theirs.$1), (mine.$2, theirs.$2)]) {
    final order = _compare(a, b);
    if (order != 0) return order;
  }
  if (mine.$3 == null || theirs.$3 == null) return 0;
  return _compare(mine.$3!, theirs.$3!);
}

(String, String, String?) _evr(String text) {
  final match = _epoch.firstMatch(text);
  final epoch = match?[1] ?? '0';
  final rest = text.substring(match?.end ?? 0);
  final dash = rest.lastIndexOf('-');
  return (
    epoch.isEmpty ? '0' : epoch,
    dash < 0 ? rest : rest.substring(0, dash),
    dash < 0 ? null : rest.substring(dash + 1),
  );
}

/// libalpm's `rpmvercmp`: one part of a version, segment by segment.
int _compare(String a, String b) {
  if (a == b) return 0;
  var (i, j) = (0, 0);
  while (i < a.length && j < b.length) {
    final (startA, startB) = (i, j);
    i = _separators.matchAsPrefix(a, i)!.end;
    j = _separators.matchAsPrefix(b, j)!.end;
    if (i >= a.length || j >= b.length) break;
    // A longer run of separators is higher: `1.0..1` over `1.0.1`.
    if (i - startA != j - startB) return i - startA < j - startB ? -1 : 1;
    final numeric = _digit.matchAsPrefix(a, i) != null;
    final kind = numeric ? _digits : _letters;
    var partA = kind.matchAsPrefix(a, i)![0]!;
    var partB = kind.matchAsPrefix(b, j)![0]!;
    i += partA.length;
    j += partB.length;
    if (partB.isEmpty) return numeric ? 1 : -1;
    if (numeric) {
      partA = partA.replaceFirst(_zeros, '');
      partB = partB.replaceFirst(_zeros, '');
      if (partA.length != partB.length) {
        return partA.length > partB.length ? 1 : -1;
      }
    }
    final order = compareByCodePoint(partA, partB);
    if (order != 0) return order.sign;
  }
  if (i >= a.length && j >= b.length) return 0;
  // `1.0.a` is over `1.0`, but `1.0a` is under it.
  if (i >= a.length) return _letter.matchAsPrefix(b, j) == null ? -1 : 1;
  return _letter.matchAsPrefix(a, i) == null ? 1 : -1;
}
