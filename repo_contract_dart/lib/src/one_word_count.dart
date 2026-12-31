import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/order.dart';
import 'package:repo_contract/src/text_split.dart';

/// Stands for live data put into a text.
const String hole = '\x00';
final Set<String> _units =
    'am bpm cm db dl dm dp dpi eur fps ft gb gbp gbps ghz gib '
            'gr hp hr hrs hz kb kbps kcal kg khz kib kj km kmh kw kwh '
            'lb lbs lm lx mah mb mbps mg mhz mib min mins ml mm mph ms '
            'oz pln pm pt px rpm sec tb usd utc vs wpm xp zl zł '
        .trim()
        .split(' ')
        .toSet();
final RegExp _tags = pythonRegExp('<[^<>]*>');
final RegExp _entity = pythonRegExp(r'&#?\w+;');
final RegExp _letters = RegExp(r'[\p{L}\p{Nl}\p{No}]', unicode: true);
final RegExp _code = pythonRegExp(
  r'\w*[_/\\@#=<>{}|$~]|\w+\.\w|\w+:\w|--?\w|.*\d',
);

/// A browser's name for a server, a cookie, and what `toString` says of an
/// object: `Size(width: 3)`.
final RegExp _machine = pythonRegExp(
  r'\bMozilla/\d|;\s*Max-Age=|^[A-Z]\w*\(\w+: ',
);
const String _marks = '.,;:!?…"\'“”„‘’()[]·•–—-+*&%°′″→←↑↓×';

/// The words of [text]. Numbers, units, single letters, paths, keys and live
/// data are none.
List<String> wordsOf(String text) {
  final plain = text
      .replaceAll(_tags, ' ')
      .replaceAll(_entity, ' ')
      .replaceAll(r'\n', ' ')
      .replaceAll(r'\t', ' ');
  return [
    for (final part in pythonSplit(plain))
      if (stripOf(part, _marks) case final word
          when !word.contains(hole) &&
              _letters.allMatches(word).length > 1 &&
              !_units.contains(word.toLowerCase()) &&
              _code.matchAsPrefix(word) == null)
        word,
  ];
}

/// Whether a text says more than one word, once the apps' own [names] are
/// taken out.
bool tooLong(String text, [Set<String> names = const {}]) {
  if (_machine.hasMatch(text)) return false;
  var left = text;
  for (final name in sortedByNumber(names, (name) => -name.runes.length)) {
    final whole = RegExp(
      '(?<![$pythonWordClass])${RegExp.escape(name)}(?![$pythonWordClass])',
      unicode: true,
    );
    left = left.replaceAll(whole, ' ');
  }
  return wordsOf(left).length > 1;
}
