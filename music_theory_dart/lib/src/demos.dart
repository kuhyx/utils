import 'package:music_theory/src/demo_support.dart';
import 'package:music_theory/src/demos_a.dart';
import 'package:music_theory/src/demos_b.dart';
import 'package:music_theory/src/synth.dart';
import 'package:music_theory/src/words.dart';
import 'package:python_compat/python_compat.dart';

/// Every demo in the order of the article, with its line in `list`.
const Map<String, ({String line, Demo Function() build})> demos = {
  'tone': (
    line: 'Section 1: a sound is a number that changes over time.',
    build: toneDemo,
  ),
  'envelope': (
    line:
        'Section 2: a 10 ms attack sounds struck, '
        'a 500 ms attack sounds bowed.',
    build: envelopeDemo,
  ),
  'waveforms': (
    line: 'Section 2: four overtone recipes at the same pitch.',
    build: waveformsDemo,
  ),
  'octaves': (
    line: 'Section 3: doubling the frequency gives the same note.',
    build: octavesDemo,
  ),
  'consonance': (
    line: 'Section 3: simple ratios lock in fast; the tritone never does.',
    build: consonanceDemo,
  ),
  'comma': (
    line: 'Section 4: twelve fifths overshoot seven octaves, audibly.',
    build: commaDemo,
  ),
  'temperament': (
    line: 'Section 5: twelve equal steps, and what the fifth costs.',
    build: temperamentDemo,
  ),
  'divisions': (
    line: 'Section 5: brute-force why the octave has twelve notes.',
    build: divisionsDemo,
  ),
  'scale': (
    line: 'Section 6: a scale is a step array folded from a root.',
    build: scaleDemo,
  ),
  'modes': (
    line: 'Section 6: all seven modes are the same array rotated.',
    build: modesDemo,
  ),
  'chords': (
    line: 'Section 7: one array element is the whole major/minor difference.',
    build: chordsDemo,
  ),
  'diatonic': (
    line: 'Section 8: the seven chords that live inside one key.',
    build: diatonicDemo,
  ),
  'transpose': (
    line: 'Section 8: the same numerals in two keys differ by one constant.',
    build: transposeDemo,
  ),
  'resolution': (
    line: 'Section 9: V7 pulls into I through a leading tone and a tritone.',
    build: resolutionDemo,
  ),
  'progressions': (
    line: 'Section 9: the loops everyone has heard.',
    build: progressionsDemo,
  ),
  'piece': (
    line: 'Section 11: the whole article in one recipe.',
    build: pieceDemo,
  ),
  'bracket': (
    line: 'Beyond the article: the same piece, then the same piece ruined.',
    build: bracketDemo,
  ),
};

/// Builds one demo. All are as loud as each other.
Demo buildDemo(String name) {
  final entry = demos[name];
  if (entry == null) {
    throw FormatException(
      'unknown demo ${pythonReprOf(name)}; '
      'choose one of ${tupleOf([...demos.keys])}',
    );
  }
  final (name: title, :section, :facts, :signal) = entry.build();
  return (
    name: title,
    section: section,
    facts: facts,
    signal: normalize(signal),
  );
}

/// The names that an argument means: one, or all of them for `all`.
List<String> demosFor(String name) => name == 'all' ? [...demos.keys] : [name];
