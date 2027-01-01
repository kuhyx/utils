import 'package:plain_docs/src/extract.dart';
import 'package:plain_docs/src/glossary.dart';
import 'package:plain_docs/src/home.dart';
import 'package:plain_docs/src/parse.dart';

const int _mostWords = 14;
const int _mostPolishSyllables = 3;
const int _shortestStem = 4;
const int _longestTail = 3;

const Set<String> _subject = {'nsubj', 'csubj', 'expl'};
const Set<String> _object = {
  'dobj', 'obj', 'iobj', 'dative', 'ccomp', 'xcomp', //
};
const Set<String> _verb = {'VERB', 'AUX'};

final RegExp _glide = RegExp('i(?=[aąeęioóuy])');
final RegExp _vowel = RegExp('[aąeęioóuy]');
final RegExp _polishLetter = RegExp('[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ]');
final RegExp _anyLetter = RegExp(r'\p{L}', unicode: true);

const Set<String> _englishHints = {
  'the', 'is', 'are', 'and', 'of', 'it', 'for', 'on', 'with', 'that', //
  'this', 'you', 'your', 'be', 'by', 'at', 'as', 'an', 'or', 'not', 'from',
  'can', 'will', 'was', 'were', 'has', 'have', 'its', "it's", 'if', 'when',
  'which', 'how', 'what',
};
const Set<String> _polishHints = {
  'nie', 'się', 'jest', 'że', 'na', 'dla', 'jak', 'co', 'ten', 'ta', 'są', //
  'czy', 'przez', 'po', 'od', 'ale', 'lub', 'oraz', 'gdy', 'jeśli', 'już',
  'tylko', 'też', 'bo', 'tak', 'ma', 'być', 'który', 'która', 'które',
  'jego', 'jej', 'ich',
};

/// Polish syllables: one for each vowel, but i before a vowel only softens.
int polishSyllables(String word) =>
    _vowel.allMatches(word.toLowerCase().replaceAll(_glide, '')).length;

/// `pl` or `en`: Polish letters or more small Polish words win.
String languageOf(String text) {
  if (_polishLetter.hasMatch(text)) return 'pl';
  final words = [for (final word in wordsOf(text)) word.toLowerCase()];
  final polish = words.where(_polishHints.contains).length;
  return polish > words.where(_englishHints.contains).length ? 'pl' : 'en';
}

/// The verdict on one text.
class Verdict {
  Verdict._({
    required this.words,
    required this.badWords,
    required this.passive,
    required this.complete,
  });

  /// How many words it has.
  final int words;

  /// The words that are too long or too rare, and what to use in place of each.
  final List<({String word, String? use})> badWords;

  /// Whether it has passive voice.
  final bool passive;

  /// Whether each sentence has a subject, a verb and an object.
  final bool complete;

  /// The names of the rules that it breaks. A label, as a cell of a table with
  /// no full stop, has only the length rule.
  List<String> broken({required bool label}) => [
    if (!label && badWords.isNotEmpty) 'words',
    if (words > _mostWords) 'length',
    if (!label && passive) 'passive',
    if (!label && !complete) 'svo',
  ];
}

/// The four rules, with the word lists of [home].
class Rules {
  /// With the glossary of each language.
  Rules(this.home, this._parser, this.glossaries);

  /// Where the lists are.
  final Home home;
  final Parser _parser;

  /// By `en` and `pl`.
  final Map<String, Glossary> glossaries;

  /// The verdict on each of [texts]; `auto` as [lang] takes each by its own.
  Future<List<Verdict>> check(List<String> texts, String lang) async {
    final groups = <String, List<int>>{};
    for (final (place, text) in texts.indexed) {
      final own = lang == 'auto' ? languageOf(text) : lang;
      (groups[own] ??= []).add(place);
    }
    if (groups.keys.where((lang) => !glossaries.containsKey(lang)).firstOrNull
        case final other?) {
      throw FormatException('no rules for the language $other');
    }
    if (groups.isEmpty) return const [];
    final parsed = await _parser.parse({
      for (final MapEntry(key: own, value: places) in groups.entries)
        own: [for (final place in places) texts[place]],
    });
    final verdicts = <int, Verdict>{
      for (final MapEntry(key: own, value: places) in groups.entries)
        for (final (index, place) in places.indexed)
          place: _judge(texts[place], parsed[own]![index], own),
    };
    return [for (var i = 0; i < texts.length; i++) verdicts[i]!];
  }

  Verdict _judge(String text, Parsed tree, String lang) {
    final glossary = glossaries[lang]!;
    return Verdict._(
      words: wordsOf(text).length,
      badWords: [
        for (final token in tree.tokens)
          if (!_wordIsFine(token, lang, glossary))
            (
              word: token.text,
              use:
                  glossary.insteadOf(token.text) ??
                  glossary.insteadOf(token.lemma),
            ),
      ],
      passive: tree.tokens.any((token) => token.dep.endsWith('pass')),
      complete: tree.roots.every((root) => _isComplete(tree, root)),
    );
  }

  bool _wordIsFine(Token token, String lang, Glossary glossary) {
    if (token.text == placeholder || !_anyLetter.hasMatch(token.text)) {
      return true;
    }
    final word = token.text.toLowerCase();
    final lemma = token.lemma.toLowerCase();
    if (glossary.has([word, token.lemma, token.norm])) return true;
    if (lang == 'en') {
      // The tail of a contraction; its head gets its own check.
      if (word.startsWith("'") || word == "n't") return true;
      final common = home.words('words_en.txt');
      if (common.contains(word) || common.contains(token.norm.toLowerCase())) {
        return true;
      }
      // A form of a common word, if that form has one syllable: "waits".
      return home.words('words_en_one_syllable.txt').contains(word) &&
          home.words('words_en_top.txt').contains(lemma);
    }
    if (glossary.hasStemOf(word)) return true;
    return polishSyllables(word) <= _mostPolishSyllables &&
        (home.words('words_pl_forms.txt').contains(word) ||
            home.words('words_pl_lemmas.txt').contains(lemma) ||
            _isCase(word));
  }

  late final Set<String> _stems = {
    for (final lemma in home.words('words_pl_lemmas.txt'))
      if (lemma.replaceFirst(polishEnding, '') case final stem
          when stem.length >= _shortestStem)
        stem,
  };

  // A case that the parser did not see through: "listą" is of "lista".
  bool _isCase(String word) {
    for (var tail = 1; tail <= _longestTail && tail < word.length; tail++) {
      if (_stems.contains(word.substring(0, word.length - tail))) return true;
    }
    return false;
  }
}

/// Whether the main verb has a subject on its left and an object on its right.
bool _isComplete(Parsed tree, int root) {
  String dep(int place) => tree.tokens[place].dep.split(':').first;
  bool isVerb(int place) => _verb.contains(tree.tokens[place].pos);
  final below = tree.children(root).toList();
  if (!isVerb(root) || below.any((place) => dep(place) == 'cop')) return false;
  // The root and each verb that an "and" ties to it.
  final verbs = [root];
  for (var i = 0; i < verbs.length; i++) {
    verbs.addAll(
      tree.children(verbs[i]).where((p) => dep(p) == 'conj' && isVerb(p)),
    );
  }
  final under = [for (final verb in verbs) ...tree.children(verb)];
  var objects = under.where((p) => _object.contains(dep(p))).toList();
  if (objects.isEmpty) {
    // "X helps you start": spaCy hangs "you" on "start", as its subject.
    objects = [
      for (final part in under)
        if (dep(part) == 'ccomp')
          ...tree.children(part).where((p) => _subject.contains(dep(p))),
    ];
  }
  final subject = below.where((p) => _subject.contains(dep(p))).firstOrNull;
  return subject != null &&
      subject < root &&
      objects.any((object) => object > root);
}
