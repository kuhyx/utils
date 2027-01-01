// A fact is one line of text, often longer than a line of code.
// ignore_for_file: no_adjacent_strings_in_list

import 'package:music_theory/src/analysis.dart';
import 'package:music_theory/src/chords.dart';
import 'package:music_theory/src/compose.dart';
import 'package:music_theory/src/degrade.dart';
import 'package:music_theory/src/demo_support.dart';
import 'package:music_theory/src/pitch.dart';
import 'package:music_theory/src/progressions.dart';
import 'package:music_theory/src/recipe.dart';
import 'package:music_theory/src/scales.dart';
import 'package:music_theory/src/synth.dart';
import 'package:music_theory/src/wav.dart';
import 'package:music_theory/src/words.dart';
import 'package:python_compat/python_compat.dart';

const int _c4 = 60;
const int _toE = 4;
const List<String> _qualities = [
  'major',
  'minor',
  'diminished',
  'augmented',
  'major7',
  'minor7',
  'dominant7',
];

final StepPattern _major = patternNamed('major');
final StepPattern _minor = patternNamed('minor');

/// Two scales.
Demo scaleDemo() {
  final major = buildScale(_c4, _major);
  final minor = buildScale(parseNote('A3'), _minor);
  return (
    name: 'scale',
    section: '6 scales',
    facts: [
      'major steps ${tupleOf(_major)} from C4 -> $major',
      'that is ${namesOf(major)}',
      'minor steps ${tupleOf(_minor)} from A3 -> ${namesOf(minor)}',
    ],
    signal: noteLine([...major, ...minor]),
  );
}

/// The seven modes.
Demo modesDemo() => (
  name: 'modes',
  section: '6 modes',
  facts: [
    for (final (index, name) in modeNames.indexed)
      '${name.padRight(10)} = major rotated $index: '
          '${tupleOf(modePattern(name))}',
    'ionian is the major scale, aeolian (rotation 5) the natural minor',
  ],
  signal: noteLine([
    for (final name in modeNames) ...buildScale(_c4, modePattern(name)),
  ], 0.25),
);

/// Seven kinds of chords on one note.
Demo chordsDemo() {
  final stacks = [for (final one in _qualities) chordNotes(_c4, one)];
  return (
    name: 'chords',
    section: '7 chord qualities',
    facts: [
      for (final (index, quality) in _qualities.indexed)
        '${quality.padRight(11)} ${tupleOf(chordQualities[quality]!)} '
            '-> ${namesOf(stacks[index])}',
    ],
    signal: chordLine(stacks, 1.5),
  );
}

/// The seven chords of C major.
Demo diatonicDemo() {
  final table = diatonicChords(_c4, _major);
  return (
    name: 'diatonic',
    section: '8 keys',
    facts: [
      for (final (degree: _, :numeral, :quality, :notes) in table)
        '${numeral.padRight(4)} ${quality.padRight(10)} ${namesOf(notes)}',
    ],
    signal: chordLine([for (final chord in table) chord.notes], 1),
  );
}

List<ProgressionChord> _inC(String name) =>
    chordsFor(_c4, _major, progressionNamed(name));

/// One progression in two keys.
Demo transposeDemo() {
  final inC = _inC('pop');
  final inE = transposeChords(inC, _toE);
  String names(List<ProgressionChord> chords) =>
      pythonStrOf([for (final chord in chords) namesOf(chord.notes)]);
  return (
    name: 'transpose',
    section: '8 transposition',
    facts: [
      '${numeralsOf(inC)} in C: ${names(inC)}',
      'add $_toE to every note -> in E: ${names(inE)}',
    ],
    signal: chordLine([
      for (final chord in [...inC, ...inE]) chord.notes,
    ], 1),
  );
}

/// The chord that wants to go home, and home.
Demo resolutionDemo() {
  final seventh = dominantSeventh(_c4, _major);
  return (
    name: 'resolution',
    section: '9 tension and resolution',
    facts: [
      'V7 in C = ${namesOf(seventh)}',
      'tritone inside it: ${namesOf([seventh[1], seventh[3]])} '
          '(six semitones apart)',
      for (final (from, to) in resolution(_c4, _major))
        '${noteName(from)} -> ${noteName(to)} by one semitone',
    ],
    signal: chordLine([seventh, stackedThirds(_c4, _major, 0)], 2),
  );
}

/// Four progressions of well-known songs.
Demo progressionsDemo() {
  final shown = {
    for (final name in ['pop', 'jazz', 'axis', 'fifties']) name: _inC(name),
  };
  return (
    name: 'progressions',
    section: '9 common progressions',
    facts: [
      for (final MapEntry(:key, :value) in shown.entries)
        '${key.padRight(8)} ${numeralsOf(value)}',
    ],
    signal: chordLine([
      for (final chords in shown.values)
        for (final chord in chords) chord.notes,
    ], 1),
  );
}

/// A whole piece from one recipe.
Demo pieceDemo() {
  const recipe = Recipe(bars: 4);
  final signal = composeRecipe(recipe);
  return (
    name: 'piece',
    section: '11 a complete composition',
    facts: [
      'key ${recipe.key} ${recipe.mode}, ${pythonFixed(recipe.tempo, 0)} bpm, '
          'degrees ${tupleOf(recipe.progression)}',
      'bass + arpeggio + seeded melody, '
          '${pythonFixed(secondsOfSignal(signal), 1)} s, loops on the bar',
    ],
    signal: signal,
  );
}

/// The same piece, whole and then ruined.
Demo bracketDemo() {
  const clean = Recipe(bars: 4, mode: 'major', tempo: 112);
  final ruined = clean.copyWith(degrade: 1);
  final (first, last) = (composeRecipe(clean), composeRecipe(ruined));
  final (start, end) = (degradedRecipe(clean), degradedRecipe(ruined));
  return (
    name: 'bracket',
    section: '12 degrade (not in the article)',
    facts: [
      'clean: ${start.mode}, '
          'centroid ${pythonFixed(spectralCentroid(first), 0)} Hz',
      'ruined: ${end.mode}, ${pythonFixed(end.tempo, 0)} bpm, '
          'centroid ${pythonFixed(spectralCentroid(last), 0)} Hz',
      'same seed, same chords: the ending is the opening, degraded',
    ],
    signal: joined([first, silence(0.5), last]),
  );
}
