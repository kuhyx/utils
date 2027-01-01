import 'package:music_theory/src/pitch.dart';
import 'package:music_theory/src/sequencer.dart';
import 'package:music_theory/src/synth.dart';

/// The volume curve of a note in a demo.
const Envelope demoEnvelope = (
  attack: 0.01,
  decay: 0.02,
  sustain: 0.9,
  release: 0.05,
);

const double _gapSeconds = 0.08;
const double _tempo = 150;

/// What one section of the article says, and how that sounds.
typedef Demo = ({
  String name,
  String section,
  List<String> facts,
  Signal signal,
});

/// Silence.
Signal silence(double seconds) => Signal(framesIn(seconds, musicSampleRate));

/// [signal] after so many seconds of silence.
Signal delayed(Signal signal, double seconds) =>
    joined([silence(seconds), signal]);

/// [parts] one after another, each with a gap of [seconds] behind it.
Signal spaced(List<Signal> parts, [double seconds = _gapSeconds]) => joined([
  for (final part in parts) ...[part, silence(seconds)],
]);

/// One note without clicks.
Signal demoTone(
  double hz,
  double seconds, [
  Waveform waveform = Waveform.sine,
]) => times(
  oscillator(hz, seconds, waveform: waveform),
  adsr(demoEnvelope, seconds),
);

/// A note for each of [frequencies].
Signal demoTones(List<double> frequencies, double seconds) =>
    spaced([for (final hz in frequencies) demoTone(hz, seconds)]);

/// Two notes at once.
Signal demoPair(double one, double other, double seconds) =>
    normalize(mix([demoTone(one, seconds), demoTone(other, seconds)]));

/// Notes one after another.
Signal noteLine(List<int> midis, [double beatsEach = 0.5]) => renderNotes(
  sequence(
    midis,
    beatsEach,
    waveform: Waveform.triangle,
    envelope: demoEnvelope,
  ),
  _tempo,
  beatsEach * midis.length,
);

/// Chords one after another.
Signal chordLine(List<List<int>> chords, double beatsEach) => renderNotes(
  [
    for (final (index, notes) in chords.indexed)
      ...stack(
        notes,
        index * beatsEach,
        beatsEach,
        waveform: Waveform.triangle,
        envelope: demoEnvelope,
      ),
  ],
  _tempo,
  beatsEach * chords.length,
);

/// The names of [midis]: `C4 E4 G4`.
String namesOf(List<int> midis) => midis.map(noteName).join(' ');
