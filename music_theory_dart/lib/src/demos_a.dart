// A fact is one line of text, often longer than a line of code.
// ignore_for_file: no_adjacent_strings_in_list

import 'package:music_theory/src/analysis.dart';
import 'package:music_theory/src/demo_support.dart';
import 'package:music_theory/src/pitch.dart';
import 'package:music_theory/src/synth.dart';
import 'package:music_theory/src/tuning.dart';
import 'package:python_compat/python_compat.dart';

const double _a3 = 220;
const List<double> _octaves = [55, 110, 220, 440, 880];
const int _mostDivisions = 25;
const List<int> _shownDivisions = [5, 7, 12, 19, 24];
const Envelope _struck = (attack: 0.01, decay: 0.1, sustain: 0.6, release: 0.2);
const Envelope _bowed = (attack: 0.5, decay: 0.1, sustain: 0.8, release: 0.2);

/// One note of 440 Hz.
Demo toneDemo() {
  final signal = demoTone(a4Hz, 1);
  return (
    name: 'tone',
    section: '1 sound as numerical change',
    facts: [
      'A4 = ${pythonFixed(a4Hz, 0)} Hz = MIDI $a4Midi',
      'one semitone up multiplies by ${pythonFixed(semitoneRatio(1), 6)}',
      'FFT peak of the render: '
          '${pythonFixed(dominantFrequency(signal), 1)} Hz',
    ],
    signal: signal,
  );
}

/// The same note with two attacks.
Demo envelopeDemo() {
  const seconds = 1.2;
  Signal shaped(Envelope envelope) =>
      times(oscillator(_a3, seconds), adsr(envelope, seconds));
  return (
    name: 'envelope',
    section: '2 envelopes',
    facts: [
      'same ${pythonFixed(_a3, 0)} Hz sine twice: '
          'attack ${pythonFixed(_struck.attack * 1000, 0)} ms '
          'then ${pythonFixed(_bowed.attack * 1000, 0)} ms',
      'the release fades to zero so neither note ends in a click',
    ],
    signal: mix([shaped(_struck), delayed(shaped(_bowed), seconds + 0.3)]),
  );
}

/// Four timbres of one note.
Demo waveformsDemo() {
  final parts = {
    for (final waveform in Waveform.values)
      waveform: demoTone(_a3, 0.5, waveform),
  };
  return (
    name: 'waveforms',
    section: '2 timbre',
    facts: [
      for (final MapEntry(:key, :value) in parts.entries)
        '${key.name}: spectral centroid '
            '${pythonFixed(spectralCentroid(value), 0)} Hz',
      'same pitch, only the overtones differ',
    ],
    signal: spaced([...parts.values], 0.2),
  );
}

/// The note A five times.
Demo octavesDemo() => (
  name: 'octaves',
  section: '3 octaves',
  facts: [
    for (final hz in _octaves)
      '${pythonFixed(hz, 0)} Hz = ${noteName(hzToMidi(hz).round())}',
  ],
  signal: demoTones(_octaves, 0.5),
);

/// Six intervals, from the calmest to the roughest.
Demo consonanceDemo() {
  const pairs = {
    'octave': 2.0,
    'perfect fifth': 1.5,
    'perfect fourth': 4 / 3,
    'major third': 1.25,
    'minor second': 16 / 15,
    'tritone': tritoneRatio,
  };
  return (
    name: 'consonance',
    section: '3 consonance',
    facts: [
      for (final name in pairs.keys)
        if (justRatios[name] case final JustRatio ratio when name != 'tritone')
          '$name: repeats after ${repeatCycles(ratio)} cycles'
        else
          'tritone (sqrt 2): the pattern never repeats',
    ],
    signal: mix([
      for (final (index, ratio) in pairs.values.indexed)
        delayed(demoPair(_a3, _a3 * ratio, 0.8), index * 1),
    ]),
  );
}

/// What is left over after twelve pure fifths.
Demo commaDemo() {
  final comma = pythagoreanComma();
  final beats = beatFrequency(a4Hz, a4Hz * comma);
  return (
    name: 'comma',
    section: '4 the Pythagorean comma',
    facts: [
      '(3/2)^12 / 2^7 = ${pythonFixed(comma, 6)} '
          '(${pythonFixed(cents(comma), 2)} cents)',
      '3^n can never equal 2^m: both are prime, so no n and m close the loop',
      'A4 against A4 x comma beats ${pythonFixed(beats, 1)} times/s',
    ],
    signal: demoPair(a4Hz, a4Hz * comma, 2),
  );
}

/// The twelve steps of an octave.
Demo temperamentDemo() {
  final fifth = fifthError(semitonesPerOctave);
  return (
    name: 'temperament',
    section: '5 equal temperament',
    facts: [
      'step = 2^(1/12) = ${pythonFixed(semitoneRatio(1), 6)}',
      'tempered fifth = 2^(7/12) = ${pythonFixed(fifth.ratio, 6)}, '
          '${pythonFixed(fifth.error * 100, 3)} % flat of 3/2',
      'MIDI 69 -> ${pythonFixed(midiToHz(69), 1)} Hz',
    ],
    signal: demoTones([
      for (var n = 0; n <= semitonesPerOctave; n++) _a3 * semitoneRatio(n),
    ], 0.25),
  );
}

/// The fifth of five ways to cut an octave.
Demo divisionsDemo() {
  final first = firstAcceptableDivision(_mostDivisions);
  final shown = _shownDivisions.map(fifthError).toList();
  return (
    name: 'divisions',
    section: '5 why twelve',
    facts: [
      for (final (:divisions, :step, :ratio, :error) in shown)
        '${'$divisions'.padLeft(2)}-TET: fifth = step ${'$step'.padLeft(2)} '
            '= ${pythonFixed(ratio, 5)}, '
            'error ${pythonFixed(error * 100, 3)} %',
      'first division within '
          '${pythonFixed(acceptableFifthError * 100, 1)} %: $first',
    ],
    signal: demoTones([
      for (final score in shown) ...[_a3, _a3 * 1.5, _a3 * score.ratio],
    ], 0.3),
  );
}
