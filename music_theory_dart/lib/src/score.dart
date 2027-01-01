import 'dart:math';

import 'package:music_theory/src/score_tokens.dart';
import 'package:music_theory/src/sequencer.dart';
import 'package:music_theory/src/synth.dart';
import 'package:python_compat/python_compat.dart';

const double _defaultVelocity = 0.5;

/// Two lengths are the same when they differ by less than this share.
const double _closeEnough = 1e-9;

/// One instrument of a score.
typedef Voice = ({
  String name,
  bool isNoise,
  Waveform waveform,
  double velocity,
});

/// A named run of bars; each voice has all of them or none.
typedef Section = ({String name, int bars, Map<String, List<Bar>> parts});

/// A piece that a person wrote as text.
typedef Score = ({
  String title,
  Meter meter,
  double tempo,
  int seed,
  int sampleRate,
  List<Voice> voices,
  List<Section> sections,
  List<String> order,
  String source,
});

/// [text] before and after the first [sign]; without one all is before.
(String, String) _cut(String text, String sign) {
  final at = text.indexOf(sign);
  return at < 0
      ? (text, '')
      : (text.substring(0, at), text.substring(at + sign.length));
}

class _Parser {
  String _title = '';
  Meter _meter = Meter(beatsPerBar, 4);
  double _tempo = 120;
  int _seed = 0;
  int _rate = musicSampleRate;
  final Map<String, Voice> _voices = {};
  final List<(Section, int)> _sections = [];
  (List<String>, int)? _order;

  void readLine(int number, String text) {
    final (head, tail) = _cut(text, ':');
    if (head.length < text.length && wordsOf(head).length == 1) {
      _readPart(pythonStrip(head), tail);
      return;
    }
    final (word, after) = _cut(text, ' ');
    final rest = pythonStrip(after);
    switch (word) {
      case 'title':
        _title = rest;
      case 'meter':
        if (_sections.isNotEmpty) {
          throw const FormatException(
            'meter must come before the first section',
          );
        }
        _meter = Meter.parse(rest);
      case 'tempo':
        _tempo = positiveOf(rest, 'tempo');
      case 'seed':
        _seed = countOf(rest, 'seed', 0);
      case 'rate':
        _rate = countOf(rest, 'rate', 1);
      case 'voice':
        _readVoice(rest);
      case 'section':
        _readSection(number, rest);
      case 'play':
        if (rest.isEmpty) {
          throw const FormatException('play needs at least one section name');
        }
        _order = (wordsOf(rest), number);
      default:
        throw FormatException('unknown directive ${pythonReprOf(word)}');
    }
  }

  void _readVoice(String rest) {
    final words = wordsOf(rest);
    if (words.isEmpty) throw const FormatException('voice needs a name');
    final name = words.first;
    if (_voices.containsKey(name)) {
      throw FormatException('duplicate voice ${pythonReprOf(name)}');
    }
    final options = words.sublist(1);
    final settings = <String, String>{};
    for (final option in options) {
      final (key, value) = _cut(option, '=');
      settings[key] = value;
    }
    final isNoise = options.contains('noise');
    if (isNoise) settings.remove('noise');
    if (settings.keys.any((key) => key != 'wave' && key != 'vel') ||
        settings.containsValue('')) {
      throw FormatException(
        'unknown voice option in ${pythonReprOf(rest)}; '
        'use noise, wave=, vel=',
      );
    }
    final wave = settings['wave'];
    if (isNoise && wave != null) {
      throw const FormatException('a noise voice takes no wave=');
    }
    final vel = settings['vel'];
    _voices[name] = (
      name: name,
      isNoise: isNoise,
      waveform: wave == null ? Waveform.triangle : Waveform.named(wave),
      velocity: vel == null ? _defaultVelocity : positiveOf(vel, 'vel'),
    );
  }

  void _readSection(int number, String rest) {
    final (name, bars) = _cut(rest, ' bars=');
    if (name.isEmpty || bars.isEmpty) {
      throw const FormatException('section needs a name and bars=N');
    }
    if (_sections.any((known) => known.$1.name == name)) {
      throw FormatException('duplicate section ${pythonReprOf(name)}');
    }
    final count = countOf(bars, 'bars', 1);
    _sections.add(((name: name, bars: count, parts: {}), number));
  }

  void _readPart(String name, String rest) {
    if (_sections.isEmpty) {
      throw const FormatException('part outside a section');
    }
    final voice = _voices[name];
    if (voice == null) {
      throw FormatException('unknown voice ${pythonReprOf(name)}');
    }
    final bars = _sections.last.$1.parts.putIfAbsent(name, () => []);
    final wanted = _meter.beats;
    final line = pythonStrip(rest).replaceAll(RegExp(r'^\|+|\|+$'), '');
    for (final text in line.split('|')) {
      final bar = [
        for (final token in wordsOf(text))
          if (voice.isNoise) drumStep(token) else noteStep(token),
      ];
      final got = bar.fold<double>(0, (sum, step) => sum + step.beats);
      if ((got - wanted).abs() > _closeEnough * max(got, wanted)) {
        throw FormatException(
          'voice $name bar ${bars.length + 1}: expected '
          '${pythonGeneral(wanted)} beats, got ${pythonGeneral(got)}',
        );
      }
      bars.add(bar);
    }
  }

  Score finish(String source) {
    if (_sections.isEmpty) {
      throw const FormatException('score has no sections');
    }
    for (final (section, number) in _sections) {
      for (final MapEntry(key: voice, value: bars) in section.parts.entries) {
        if (bars.length == section.bars) continue;
        throw FormatException(
          'line $number: section ${section.name}: voice $voice has '
          '${bars.length} bars, expected ${section.bars}',
        );
      }
    }
    final names = [for (final (section, _) in _sections) section.name];
    final (order, number) = _order ?? (names, 0);
    for (final name in order) {
      if (!names.contains(name)) {
        throw FormatException(
          'line $number: unknown section ${pythonReprOf(name)}',
        );
      }
    }
    return (
      title: _title,
      meter: _meter,
      tempo: _tempo,
      seed: _seed,
      sampleRate: _rate,
      voices: _voices.values.toList(),
      sections: [for (final (section, _) in _sections) section],
      order: order,
      source: source,
    );
  }
}

/// Reads the text of a score; an error names its line.
Score parseScore(String text) {
  final parser = _Parser();
  for (final (index, raw) in pythonSplitLines(text).indexed) {
    final line = pythonStrip(raw);
    if (line.isEmpty || line.startsWith('#')) continue;
    try {
      parser.readLine(index + 1, line);
    } on FormatException catch (error) {
      throw FormatException('line ${index + 1}: ${error.message}');
    }
  }
  return parser.finish(text);
}
