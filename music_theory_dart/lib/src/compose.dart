import 'package:music_theory/src/degrade.dart';
import 'package:music_theory/src/pitch.dart';
import 'package:music_theory/src/progressions.dart';
import 'package:music_theory/src/random.dart';
import 'package:music_theory/src/recipe.dart';
import 'package:music_theory/src/scales.dart';
import 'package:music_theory/src/score.dart';
import 'package:music_theory/src/score_events.dart';
import 'package:music_theory/src/sequencer.dart';
import 'package:music_theory/src/synth.dart';

const double _bassVelocity = 0.9;
const double _arpeggioVelocity = 0.35;
const double _melodyVelocity = 0.5;
const int _arpeggioNotesPerBeat = 2;
const List<int> _arpeggioOrder = [0, 1, 2, 1];

/// The melody stays within two octaves.
const int _melodyDegrees = 14;

/// Small steps are more likely than jumps.
const List<int> _melodySteps = [-2, -1, -1, 0, 1, 1, 2];

const Envelope _bassEnvelope = (
  attack: 0.02,
  decay: 0.1,
  sustain: 0.7,
  release: 0.2,
);
const Envelope _arpeggioEnvelope = (
  attack: 0.005,
  decay: 0.05,
  sustain: 0.5,
  release: 0.05,
);
const Envelope _melodyEnvelope = (
  attack: 0.02,
  decay: 0.08,
  sustain: 0.6,
  release: 0.1,
);

/// The notes of the chord of each bar.
List<List<int>> _chordOfBar(Recipe recipe) {
  final chords = chordsFor(
    parseNote(recipe.key),
    patternNamed(recipe.mode),
    recipe.progression,
  );
  if (chords.isEmpty && recipe.bars > 0) {
    throw const FormatException('the progression has no chords');
  }
  return [
    for (var bar = 0; bar < recipe.bars; bar++)
      chords[bar % chords.length].notes,
  ];
}

/// One long low note in each bar.
List<NoteEvent> bassLine(Recipe recipe) => [
  for (final (bar, notes) in _chordOfBar(recipe).indexed)
    NoteEvent(
      notes.first - semitonesPerOctave,
      (bar * beatsPerBar).toDouble(),
      beatsPerBar.toDouble(),
      velocity: _bassVelocity,
      waveform: Waveform.triangle,
      envelope: _bassEnvelope,
    ),
];

/// The notes of each chord one after another, up and down.
List<NoteEvent> arpeggio(Recipe recipe) => [
  for (final (bar, notes) in _chordOfBar(recipe).indexed)
    for (var slot = 0; slot < beatsPerBar * _arpeggioNotesPerBeat; slot++)
      NoteEvent(
        notes[_arpeggioOrder[slot % _arpeggioOrder.length] % notes.length],
        bar * beatsPerBar + slot / _arpeggioNotesPerBeat,
        1 / _arpeggioNotesPerBeat,
        velocity: _arpeggioVelocity,
        waveform: recipe.waveform,
        envelope: _arpeggioEnvelope,
      ),
];

/// The note of [chord] in any near octave that is closest to [midi]; of two
/// the lower one.
int _nearest(int midi, List<int> chord) =>
    [
      for (final note in chord)
        for (final octave in const [-1, 0, 1])
          note + octave * semitonesPerOctave,
    ].reduce((best, note) {
      final gain = (best - midi).abs() - (note - midi).abs();
      return gain > 0 || (gain == 0 && note < best) ? note : best;
    });

/// A random walk over the scale that is on a note of the chord at the start of
/// each bar.
List<NoteEvent> melody(Recipe recipe) {
  final random = Generator([recipe.seed]);
  final root = parseNote(recipe.key) + semitonesPerOctave;
  final pattern = patternNamed(recipe.mode);
  final restChance = restProbability(recipe.degrade);
  final found = <NoteEvent>[];
  var degree = pattern.length;
  for (final (bar, chord) in _chordOfBar(recipe).indexed) {
    for (var beat = 0; beat < beatsPerBar; beat++) {
      final walked = degree + random.choice<int>(_melodySteps);
      degree = walked.clamp(0, _melodyDegrees);
      final note = pitchAtDegree(root, pattern, degree);
      if (random.random() < restChance) continue;
      found.add(
        NoteEvent(
          beat == 0 ? _nearest(note, chord) : note,
          (bar * beatsPerBar + beat).toDouble(),
          1,
          velocity: _melodyVelocity,
          waveform: Waveform.triangle,
          envelope: _melodyEnvelope,
          cents: detuneCents(recipe.degrade, random),
        ),
      );
    }
  }
  return found;
}

/// All notes of a recipe as it is played.
List<NoteEvent> recipeNotes(Recipe recipe) {
  final played = degradedRecipe(recipe);
  return [...bassLine(played), ...arpeggio(played), ...melody(played)];
}

/// The finished sound of a recipe.
Signal composeRecipe(Recipe recipe) {
  final played = degradedRecipe(recipe);
  final clean = renderNotes(
    recipeNotes(recipe),
    played.tempo,
    (played.bars * beatsPerBar).toDouble(),
    sampleRate: played.sampleRate,
  );
  return normalize(
    wornSignal(clean, played.degrade, played.sampleRate, played.seed),
  );
}

/// The finished sound of a score.
Signal composeScore(Score piece) => normalize(renderScore(piece));
