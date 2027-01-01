final RegExp _suffix = RegExp(r'(\.[A-Za-z~][A-Za-z0-9~]*)*$');

/// Compares two versions as `sort -V` does: numbers by their value, and an
/// ending such as `.rc` only when what stands before it is the same.
int compareVersions(String a, String b) {
  if (a == b) return 0;
  final bases = [
    for (final text in [a, b])
      text.substring(0, _suffix.firstMatch(text)!.start),
  ];
  final byBase = bases.first == bases.last
      ? 0
      : _compare(bases.first, bases.last);
  if (byBase != 0) return byBase;
  final whole = _compare(a, b);
  return whole != 0 ? whole : a.compareTo(b);
}

bool _isDigit(String text, int at) =>
    at < text.length && text.codeUnitAt(at) ^ 0x30 < 10;

/// `~` stands before the end, the end before letters, letters before signs.
int _rank(String text, int at) {
  if (at >= text.length) return -1;
  final sign = text.codeUnitAt(at);
  if (_isDigit(text, at)) return 0;
  if (RegExp('[A-Za-z]').hasMatch(text[at])) return sign;
  return text[at] == '~' ? -2 : sign + 256;
}

int _compare(String a, String b) {
  var i = 0;
  var j = 0;
  while (i < a.length || j < b.length) {
    while (i < a.length && !_isDigit(a, i) || j < b.length && !_isDigit(b, j)) {
      final byRank = _rank(a, i).compareTo(_rank(b, j));
      if (byRank != 0) return byRank;
      i++;
      j++;
    }
    final numbers = <BigInt>[];
    for (final (text, from) in [(a, i), (b, j)]) {
      var end = from;
      while (_isDigit(text, end)) {
        end++;
      }
      numbers.add(
        end == from ? BigInt.zero : BigInt.parse(text.substring(from, end)),
      );
      if (numbers.length == 1) {
        i = end;
      } else {
        j = end;
      }
    }
    final byNumber = numbers.first.compareTo(numbers.last);
    if (byNumber != 0) return byNumber;
  }
  return 0;
}
