import 'package:music_theory/src/score.dart';
import 'package:music_theory/src/score_tokens.dart';
import 'package:music_theory/src/sequencer.dart';
import 'package:music_theory/src/synth.dart';

const Envelope _noteEnvelope = (
  attack: 0.01,
  decay: 0.08,
  sustain: 0.6,
  release: 0.08,
);

/// The sections as they are played, each with the beat on which it starts.
Iterable<(double, Section)> _timeline(Score piece) sync* {
  final byName = {for (final section in piece.sections) section.name: section};
  var beat = 0.0;
  for (final section in piece.order.map((name) => byName[name]!)) {
    yield (beat, section);
    beat += section.bars * piece.meter.beats;
  }
}

/// The steps of one voice, each with the beat on which it starts.
Iterable<(double, Step)> _steps(Score piece, Voice voice) sync* {
  for (final (offset, section) in _timeline(piece)) {
    final bars = section.parts[voice.name] ?? const <Bar>[];
    for (final (index, bar) in bars.indexed) {
      var beat = offset + index * piece.meter.beats;
      for (final step in bar) {
        yield (beat, step);
        beat += step.beats;
      }
    }
  }
}

/// How many beats the whole piece lasts.
double scoreBeats(Score piece) =>
    _timeline(piece).fold(0, (sum, part) => sum + part.$2.bars) *
    piece.meter.beats;

/// The notes of every voice that plays notes.
List<NoteEvent> scoreNotes(Score piece) => [
  for (final voice in piece.voices)
    if (!voice.isNoise)
      for (final (beat, step) in _steps(piece, voice))
        if (step.midi case final int midi)
          NoteEvent(
            midi,
            beat,
            step.beats,
            velocity: voice.velocity,
            waveform: voice.waveform,
            envelope: _noteEnvelope,
          ),
];

/// The hits of every voice that plays drums, with the place of the voice: it
/// is a part of the seed of its noise.
List<(int, List<DrumHit>)> scoreDrums(Score piece) => [
  for (final (index, voice) in piece.voices.indexed)
    if (voice.isNoise)
      (
        index,
        [
          for (final (beat, step) in _steps(piece, voice))
            if (step.drum case final DrumKind kind)
              (
                kind: kind,
                start: beat,
                beats: step.beats,
                velocity: voice.velocity,
              ),
        ],
      ),
];

/// The whole piece as sound, as loud as it comes.
Signal renderScore(Score piece) {
  final beats = scoreBeats(piece);
  final (:tempo, :sampleRate, :seed) = (
    tempo: piece.tempo,
    sampleRate: piece.sampleRate,
    seed: piece.seed,
  );
  final notes = scoreNotes(piece);
  final total = renderNotes(notes, tempo, beats, sampleRate: sampleRate);
  for (final (index, hits) in scoreDrums(piece)) {
    final drums = renderHits(
      hits,
      tempo,
      beats,
      seed: [seed, index],
      sampleRate: sampleRate,
    );
    for (var i = 0; i < total.length; i++) {
      total[i] += drums[i];
    }
  }
  return total;
}
