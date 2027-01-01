import 'package:music_theory/src/biquad.dart';
import 'package:music_theory/src/envelopes.dart';
import 'package:music_theory/src/sfx.dart';
import 'package:music_theory/src/sfx_layers.dart';
import 'package:music_theory/src/sweep.dart';

/// How loud a cast is.
const double castPeak = 0.6;

/// How loud a hit is.
const double hitPeak = 0.7;

/// How loud an impact is: the loudest of the three.
const double impactPeak = 0.9;

/// The sounds of arcane.
final List<Sfx> arcaneSounds = [
  makeSfx('arcane_cast', [
    const Layer(
      Tone(Wave.triangle, pitch: Pitch(hz: [330, 990], vibratoSemitones: 0.3)),
      Shape(attack: 0.03, hold: 0.15, decay: 0.12),
    ),
    const Layer(
      Tone(Wave.square, duty: 0.25, pitch: Pitch(hz: [660, 1980])),
      Shape(attack: 0.05, hold: 0.12, decay: 0.1),
      filter: Filter(FilterKind.lowpass, hz: [1500, 5000]),
      gain: 0.3,
    ),
  ], peak: castPeak),
  makeSfx('arcane_hit', [
    transient(highHz: 3000, gain: 0.6),
    const Layer(
      Tone(Wave.square, duty: 0.25, pitch: Pitch(hz: [1200, 300])),
      Shape(attack: 0.002, hold: 0.01, punch: 0.3, decay: 0.12),
      filter: Filter(FilterKind.lowpass, hz: [4000]),
      grit: Grit(ringHz: 220),
    ),
  ], peak: hitPeak),
  makeSfx('arcane_impact', [
    transient(seconds: 0.012, highHz: 2000),
    const Layer(
      Tone(Wave.square, pitch: Pitch(hz: [800, 120])),
      Shape(attack: 0.002, hold: 0.03, punch: 0.4, decay: 0.3),
      filter: Filter(FilterKind.lowpass, hz: [3000, 600], resonance: 3),
      grit: Grit(ringHz: 90),
    ),
    sub(110, 45, 0.3),
    rumble(800, const Shape(attack: 0.01, decay: 0.4), gain: 0.4),
  ], peak: impactPeak),
];

/// The sounds of fire.
final List<Sfx> fireSounds = [
  makeSfx('fire_cast', [
    whoosh([400, 1500], const Shape(attack: 0.12, hold: 0.03, decay: 0.12)),
    crackle(
      25,
      const Shape(attack: 0.05, hold: 0.15, decay: 0.07),
      const Filter(FilterKind.highpass, hz: [2000]),
      gain: 0.5,
    ),
    const Layer(
      Tone(Wave.saw, pitch: Pitch(hz: [110, 220])),
      Shape(attack: 0.1, decay: 0.12),
      filter: Filter(FilterKind.lowpass, hz: [600]),
      gain: 0.3,
    ),
  ], peak: castPeak),
  makeSfx('fire_hit', [
    transient(seconds: 0.008, highHz: 2000),
    rumble(
      2000,
      const Shape(attack: 0.002, hold: 0.03, punch: 0.5, decay: 0.15),
      gain: 1,
    ),
    crackle(
      20,
      const Shape(attack: 0, decay: 0.1),
      const Filter(FilterKind.highpass, hz: [1500]),
      gain: 0.4,
    ),
  ], peak: hitPeak),
  makeSfx('fire_impact', [
    rumble(2000, const Shape(attack: 0.002, punch: 0.5, decay: 0.25), gain: 1),
    crackle(
      20,
      const Shape(attack: 0.01, hold: 0.15, decay: 0.25),
      const Filter(FilterKind.highpass, hz: [1500]),
    ),
    rumble(400, const Shape(attack: 0.01, hold: 0.1, decay: 0.3)),
    sub(70, 40, 0.25),
  ], peak: impactPeak),
];

/// The sounds of water.
final List<Sfx> waterSounds = [
  makeSfx('water_cast', [
    const Layer(
      Tone(
        Wave.sine,
        pitch: Pitch(
          hz: [300, 1200],
          glide: 0.03,
          repeat: 0.05,
          jumpSemitones: 4,
          jumpEvery: 0.05,
        ),
      ),
      Shape(attack: 0.01, hold: 0.2, decay: 0.1),
      gain: 0.7,
    ),
    whoosh(
      [800, 3000],
      const Shape(attack: 0.1, hold: 0.1, decay: 0.1),
      q: 1.5,
      gain: 0.5,
    ),
  ], peak: castPeak),
  makeSfx('water_hit', [
    whoosh(
      [3000, 800],
      const Shape(attack: 0.003, hold: 0.02, punch: 0.3, decay: 0.23),
      q: 1,
    ),
    const Layer(
      Tone(
        Wave.sine,
        pitch: Pitch(
          hz: [300, 1200],
          glide: 0.03,
          repeat: 0.05,
          jumpSemitones: 4,
          jumpEvery: 0.05,
        ),
      ),
      Shape(attack: 0, hold: 0.1, decay: 0.05),
      gain: 0.5,
    ),
  ], peak: hitPeak),
  makeSfx('water_impact', [
    transient(highHz: 1500),
    whoosh(
      [3000, 600],
      const Shape(attack: 0.003, punch: 0.4, decay: 0.35),
      q: 0.9,
    ),
    const Layer(
      Tone(
        Wave.sine,
        pitch: Pitch(
          hz: [300, 1200],
          glide: 0.03,
          repeat: 0.05,
          jumpSemitones: 4,
          jumpEvery: 0.05,
        ),
      ),
      Shape(attack: 0, hold: 0.3, decay: 0.1),
      gain: 0.5,
      delay: 0.05,
    ),
    sub(80, 40, 0.25, gain: 0.7),
  ], peak: impactPeak),
];
