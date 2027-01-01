import 'package:music_theory/src/synth.dart';
import 'package:music_theory/src/words.dart';
import 'package:python_compat/python_compat.dart';

/// Everything that a composed piece is made from: the same recipe is the same
/// piece, sample by sample.
class Recipe {
  /// Creates the recipe.
  const Recipe({
    this.key = 'A3',
    this.mode = 'minor',
    this.tempo = 100,
    this.progression = const [1, 6, 3, 7],
    this.bars = 8,
    this.seed = 0,
    this.waveform = Waveform.saw,
    this.degrade = 0,
    this.sampleRate = musicSampleRate,
  });

  /// Reads the object of a recipe file; what is not there has its default.
  factory Recipe.fromJson(Map<String, Object?> data) {
    const base = Recipe();
    final known = base.toJson();
    final unknown = [
      for (final key in data.keys)
        if (!known.containsKey(key)) key,
    ]..sort(compareByCodePoint);
    if (unknown.isNotEmpty) {
      throw FormatException('unknown recipe keys: ${pythonStrOf(unknown)}');
    }
    Object? read(String name) =>
        data.containsKey(name) ? data[name] : known[name];
    return Recipe(
      key: _textOf(read('key')),
      mode: _textOf(read('mode')),
      tempo: _numberOf(read('tempo_bpm')),
      progression: switch (read('progression')) {
        final List<Object?> degrees => degrees.map(_wholeOf).toList(),
        final other => throw _expected('a list of integers', other),
      },
      bars: _wholeOf(read('bars')),
      seed: _wholeOf(read('seed')),
      waveform: Waveform.named(_textOf(read('waveform'))),
      degrade: _numberOf(read('degrade')),
      sampleRate: _wholeOf(read('sample_rate')),
    );
  }

  /// The root note, such as `A3`.
  final String key;

  /// A scale or a mode.
  final String mode;

  /// Beats in a minute.
  final double tempo;

  /// The chords, 1 to 7; one for each bar, again and again.
  final List<int> progression;

  /// How many bars of four beats.
  final int bars;

  /// Which melody.
  final int seed;

  /// The sound of the arpeggio.
  final Waveform waveform;

  /// 0 is clean, 1 is ruined.
  final double degrade;

  /// Samples in a second.
  final int sampleRate;

  /// The same recipe with other values.
  Recipe copyWith({String? mode, double? tempo, double? degrade}) => Recipe(
    key: key,
    mode: mode ?? this.mode,
    tempo: tempo ?? this.tempo,
    progression: progression,
    bars: bars,
    seed: seed,
    waveform: waveform,
    degrade: degrade ?? this.degrade,
    sampleRate: sampleRate,
  );

  /// The recipe as its file has it.
  Map<String, Object> toJson() => {
    'key': key,
    'mode': mode,
    'tempo_bpm': tempo,
    'progression': progression,
    'bars': bars,
    'seed': seed,
    'waveform': waveform.name,
    'degrade': degrade,
    'sample_rate': sampleRate,
  };
}

FormatException _expected(String what, Object? value) =>
    FormatException('expected $what, got ${pythonWords(value)}');

String _textOf(Object? value) =>
    value is String ? value : throw _expected('a string', value);

double _numberOf(Object? value) => switch (value) {
  final num number => number.toDouble(),
  final BigInt number => number.toDouble(),
  _ => throw _expected('a number', value),
};

int _wholeOf(Object? value) => switch (value) {
  final int number => number,
  final BigInt number => throw FormatException('$number is too large'),
  _ => throw _expected('an integer', value),
};
