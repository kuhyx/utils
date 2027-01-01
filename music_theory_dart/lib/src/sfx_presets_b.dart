import 'package:music_theory/src/biquad.dart';
import 'package:music_theory/src/envelopes.dart';
import 'package:music_theory/src/sfx.dart';
import 'package:music_theory/src/sfx_layers.dart';
import 'package:music_theory/src/sfx_presets_a.dart';
import 'package:music_theory/src/sweep.dart';

/// The sounds of lightning.
final List<Sfx> lightningSounds = [
  makeSfx('lightning_cast', [
    _arc(200, 900, const Shape(attack: 0.05, hold: 0.15, decay: 0.1)),
    const Layer(
      Tone(Wave.saw, pitch: Pitch(hz: [110, 165])),
      Shape(attack: 0.05, hold: 0.15, decay: 0.1),
      grit: Grit(crushBits: 5),
      gain: 0.4,
    ),
    crackle(
      60,
      const Shape(attack: 0.1, hold: 0.1, decay: 0.1),
      const Filter(FilterKind.highpass, hz: [4000]),
      gain: 0.4,
    ),
  ], peak: castPeak),
  makeSfx('lightning_hit', [
    const Layer(Tone(Wave.noise), Shape(attack: 0, hold: 0.002, decay: 0.008)),
    _arc(
      1200,
      600,
      const Shape(attack: 0.001, hold: 0.04, punch: 0.3, decay: 0.08),
    ),
    const Layer(
      Tone(Wave.saw, pitch: Pitch(hz: [110])),
      Shape(attack: 0.002, decay: 0.06),
      grit: Grit(crushBits: 4),
      gain: 0.5,
    ),
  ], peak: hitPeak),
  makeSfx('lightning_impact', [
    const Layer(Tone(Wave.noise), Shape(attack: 0, hold: 0.002, decay: 0.008)),
    _arc(
      1500,
      500,
      const Shape(attack: 0.001, hold: 0.06, punch: 0.4, decay: 0.12),
    ),
    const Layer(
      Tone(Wave.saw, pitch: Pitch(hz: [110])),
      Shape(attack: 0.002, hold: 0.08, decay: 0.1),
      grit: Grit(crushBits: 4),
      gain: 0.5,
    ),
    rumble(200, const Shape(attack: 0.02, hold: 0.1, decay: 0.7), gain: 0.8),
  ], peak: impactPeak),
];

/// The sounds of earth.
final List<Sfx> earthSounds = [
  makeSfx('earth_cast', [
    const Layer(
      Tone(Wave.triangle, pitch: Pitch(hz: [55, 140])),
      Shape(attack: 0.08, hold: 0.15, decay: 0.1),
      gain: 0.9,
    ),
    _gravel(60, const Shape(attack: 0.1, hold: 0.15, decay: 0.08)),
    rumble(300, const Shape(attack: 0.1, hold: 0.1, decay: 0.1), gain: 0.3),
  ], peak: castPeak),
  makeSfx('earth_hit', [
    sub(60, 35, 0.2, gain: 1),
    rumble(
      300,
      const Shape(attack: 0.002, hold: 0.03, punch: 0.3, decay: 0.17),
    ),
    _gravel(100, const Shape(attack: 0, hold: 0.2, decay: 0.1)),
  ], peak: hitPeak),
  makeSfx('earth_impact', [
    rumble(1500, const Shape(attack: 0, hold: 0.002, decay: 0.012), gain: 0.6),
    sub(60, 30, 0.35, gain: 1),
    rumble(300, const Shape(attack: 0.002, punch: 0.5, decay: 0.35)),
    _gravel(110, const Shape(attack: 0.02, hold: 0.25, decay: 0.1)),
  ], peak: impactPeak),
];

/// The sounds of wind.
final List<Sfx> windSounds = [
  makeSfx('wind_cast', [
    whoosh([250, 1800], const Shape(attack: 0.15, hold: 0.1, decay: 0.1), q: 5),
    whoosh(
      [500, 2500],
      const Shape(attack: 0.1, hold: 0.1, decay: 0.15),
      q: 2,
      gain: 0.4,
    ),
  ], peak: castPeak),
  makeSfx('wind_hit', [
    whoosh(
      [300, 1500, 400],
      const Shape(attack: 0.08, hold: 0.1, decay: 0.12),
      q: 4,
    ),
    whoosh(
      [200, 900, 300],
      const Shape(attack: 0.08, hold: 0.1, decay: 0.12),
      q: 1.5,
      gain: 0.4,
    ),
  ], peak: hitPeak),
  makeSfx('wind_impact', [
    whoosh(
      [200, 1200, 300],
      const Shape(attack: 0.1, hold: 0.3, decay: 0.25),
      q: 3,
    ),
    rumble(250, const Shape(attack: 0.05, hold: 0.2, decay: 0.3), gain: 0.6),
    const Layer(
      Tone(Wave.noise),
      Shape(attack: 0.05, hold: 0.1, decay: 0.15),
      filter: Filter(FilterKind.bandpass, hz: [600, 3000, 800], resonance: 6),
      gain: 0.3,
      delay: 0.1,
    ),
  ], peak: impactPeak),
];

/// A square wave jumping 7 semitones up and down along a glide.
Layer _arc(double from, double to, Shape shape) => Layer(
  Tone(
    Wave.square,
    pitch: Pitch(hz: [from, to], jumpSemitones: 7, jumpEvery: 0.012),
  ),
  shape,
  filter: const Filter(FilterKind.highpass, hz: [500]),
  gain: 0.6,
);

/// Stone on stone: short grains, low enough to stay heavy.
Layer _gravel(double rate, Shape shape) => crackle(
  rate,
  shape,
  const Filter(FilterKind.bandpass, hz: [1500], resonance: 1.5),
  gain: 0.35,
);
