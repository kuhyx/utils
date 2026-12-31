final RegExp _pattern = RegExp(
  r'^\s*v?(?:([0-9]+)!)?([0-9]+(?:\.[0-9]+)*)'
  '(?:[._-]?(alpha|a|beta|b|preview|pre|c|rc)[._-]?([0-9]+)?)?'
  '(?:-([0-9]+)|[._-]?(post|rev|r)[._-]?([0-9]+)?)?'
  '(?:[._-]?(dev)[._-]?([0-9]+)?)?'
  r'(?:\+([a-z0-9]+(?:[._-][a-z0-9]+)*))?\s*$',
  caseSensitive: false,
);

const Map<String, int> _stages = {
  'alpha': 0, 'a': 0, 'beta': 1, 'b': 1, //
  'preview': 2, 'pre': 2, 'c': 2, 'rc': 2,
};

/// A version in the order of PEP 440, as `packaging.version` has it.
class Version implements Comparable<Version> {
  Version._(this._key, {required this.isPrerelease});

  /// Reads [raw], or gives null when it is no such version.
  static Version? tryParse(String raw) {
    final match = _pattern.firstMatch(raw);
    if (match == null) return null;
    BigInt number(int group) => BigInt.parse(match[group] ?? '0');
    final release = match[2]!.split('.').map(BigInt.parse).toList();
    while (release.isNotEmpty && release.last == BigInt.zero) {
      release.removeLast();
    }
    final stage = _stages[match[3]?.toLowerCase()];
    final hasPost = match[5] != null || match[6] != null;
    final hasDev = match[8] != null;
    final local = match[10]?.toLowerCase().split(RegExp('[._-]'));
    return Version._([
      [number(1)],
      release,
      // A dev release of the final comes before each pre-release of it.
      if (stage != null)
        [BigInt.from(stage), number(4)]
      else
        [BigInt.from(hasDev && !hasPost ? -1 : _stages.length)],
      [if (hasPost) number(match[5] == null ? 7 : 5)],
      if (hasDev) [BigInt.zero, number(9)] else [BigInt.one],
      // Text comes before a number, and no local part before both.
      [
        for (final part in local ?? const <String>[])
          BigInt.tryParse(part) ?? part,
      ],
    ], isPrerelease: stage != null || hasDev);
  }

  final List<List<Object>> _key;

  /// The first number of the release.
  BigInt get major => _release(0);

  /// The second number of the release.
  BigInt get minor => _release(1);

  BigInt _release(int at) =>
      _key[1].length > at ? _key[1][at] as BigInt : BigInt.zero;

  /// Whether this is an alpha, beta, candidate or dev release.
  final bool isPrerelease;

  @override
  int compareTo(Version other) {
    for (var i = 0; i < _key.length; i++) {
      final (mine, theirs) = (_key[i], other._key[i]);
      for (var j = 0; j < mine.length && j < theirs.length; j++) {
        final order = switch ((mine[j], theirs[j])) {
          (final BigInt a, final BigInt b) => a.compareTo(b),
          (final String a, final String b) => a.compareTo(b),
          (final BigInt _, _) => 1,
          _ => -1,
        };
        if (order != 0) return order;
      }
      if (mine.length != theirs.length) return mine.length - theirs.length;
    }
    return 0;
  }
}
