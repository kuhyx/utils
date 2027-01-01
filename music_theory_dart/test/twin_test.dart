@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:music_theory/music_theory.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

/// numpy is not in the system Python, so `uv` brings the version of
/// `requirements.txt`.
const List<String> _uv = [
  ...['run', '--quiet', '--no-project', '--with', 'numpy==2.5.5'],
  ...['python', 'test/twin_program.py'],
];

const List<String> _notes = [
  'C4', 'a3', 'Bb2', 'F#5', 'Cb4', 'E', 'H2', '', 'G-1', 'B9', 'D##3', //
];
const List<String> _modes = [
  'major', 'minor', 'Dorian', 'phrygian', 'lydian', 'mixolydian', 'locrian', //
  'aeolian', 'ionian', 'blues', '', 'pentatonic',
];

Object? _plain(Object? value) => switch (value) {
  (final Object? a, final Object? b) => [a, b],
  (:final int degree, :final String numeral, :final List<int> notes) => [
    ...[degree, numeral, notes],
  ],
  (
    :final int degree,
    :final String numeral,
    :final String quality,
    :final List<int> notes,
  ) =>
    [degree, numeral, quality, notes],
  (
    :final int divisions,
    :final int step,
    :final double ratio,
    :final double error,
  ) =>
    [divisions, step, ratio, error],
  final List<Object?> list => list.map(_plain).toList(),
  _ => value,
};

Object? _said(Object? Function() call) {
  try {
    return _plain(call());
  } on FormatException catch (error) {
    return {'error': error.message};
  }
}

/// The same, but for the last bits of a number.
Matcher _like(Object? value) => switch (value) {
  final double number => closeTo(number, 1e-9 * max(1, number.abs())),
  final List<Object?> list => _Each(list.map(_like).toList()),
  _ => equals(value),
};

class _Each extends Matcher {
  _Each(this.parts);

  final List<Matcher> parts;

  @override
  Description describe(Description description) =>
      description.addAll('[', ', ', ']', parts);

  @override
  bool matches(Object? item, Map<Object?, Object?> matchState) =>
      item is List &&
      item.length == parts.length &&
      parts.indexed.every((part) => part.$2.matches(item[part.$1], matchState));
}

void main() {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '60');
  final random = Random(seed);
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  bool chance(int percent) => random.nextInt(100) < percent;
  double upTo(num most) => random.nextDouble() * most;
  int from(int least, int most) => least + random.nextInt(most - least + 1);

  late Directory temp;
  late Process python;
  late StreamIterator<String> answers;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('music-twin-');
    python = await Process.start(
      'uv',
      _uv,
      environment: {
        'PYTHONPATH': '${Directory.current.parent.path}/music_theory',
        'PYTHONDONTWRITEBYTECODE': '1',
      },
    );
    unawaited(stderr.addStream(python.stderr));
    answers = StreamIterator(
      python.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
  });

  tearDownAll(() async {
    await python.stdin.close();
    await python.exitCode;
    temp.deleteSync(recursive: true);
  });

  Future<Object?> ask(List<Object?> request) async {
    python.stdin.writeln(jsonEncode(request));
    if (!await answers.moveNext()) throw StateError('Python ended: $request');
    return jsonDecode(answers.current);
  }

  Future<void> same(
    String module,
    String function,
    List<Object?> arguments,
    Object? Function() call,
  ) async {
    final wanted = await ask([module, function, arguments]);
    expect(
      _said(call),
      _like(wanted),
      reason: 'seed $seed: $module.$function $arguments',
    );
  }

  List<int> pattern() => chance(80)
      ? pick(stepPatterns.values.toList())
      : [for (var i = from(0, 8); i > 0; i--) from(0, 4)];

  test('the same theory', () async {
    for (var round = 0; round < rounds * 5; round++) {
      final root = from(20, 100);
      final steps = pattern();
      final name = pick(_notes);
      final mode = pick(_modes);
      final hz = chance(5) ? 0.0 : upTo(5000);
      final number = from(-3, 30);
      final quality = pick([...chordQualities.keys, 'sus4', "it's"]);
      await same('pitch', 'parse_note', [name], () => parseNote(name));
      await same('pitch', 'note_name', [number], () => noteName(number));
      await same('pitch', 'hz_to_midi', [hz], () => hzToMidi(hz));
      await same('pitch', 'midi_to_hz', [root], () => midiToHz(root));
      await same('pitch', 'cents', [hz], () => cents(hz));
      await same('scales', 'build', [
        root,
        steps,
      ], () => buildScale(root, steps));
      await same('scales', 'mode', [mode], () => modePattern(mode));
      await same('tuning', 'fifth_error', [number], () => fifthError(number));
      await same('tuning', 'stack_fifths', [
        number.abs(),
      ], () => stackFifths(number.abs()));
      await same('tuning', 'best_divisions', [
        number,
      ], () => bestDivisions(number));
      await same('chords', 'chord', [
        root,
        quality,
      ], () => chordNotes(root, quality));
      if (stepPatterns.containsValue(steps) && steps.length == 7) {
        await same('chords', 'diatonic_chords', [
          root,
          steps,
        ], () => diatonicChords(root, steps));
        await same('chords', 'resolution', [
          root,
          steps,
        ], () => resolution(root, steps));
        final degrees = [for (var i = from(1, 5); i > 0; i--) from(0, 8)];
        await same('progressions', 'chords_for', [
          root,
          steps,
          degrees,
        ], () => chordsFor(root, steps, degrees));
      }
    }
  });

  test('the same numbers of a signal', () async {
    for (var round = 0; round < rounds; round++) {
      final signal = signalFrom(from(2, 700), (_) => upTo(2) - 1);
      final python = {'signal': signal};
      final rate = pick([22050, 44100, 8000]);
      final (low, high) = (upTo(1000), 1000 + upTo(3000));
      await same('analysis', 'dominant_frequency', [
        python,
        rate,
      ], () => dominantFrequency(signal, sampleRate: rate));
      await same('analysis', 'spectral_centroid', [
        python,
        rate,
      ], () => spectralCentroid(signal, sampleRate: rate));
      await same('analysis', 'band_energy', [
        python,
        low,
        high,
        rate,
      ], () => bandEnergy(signal, low, high, sampleRate: rate));
      await same('synth', 'lowpass', [
        python,
        low,
        rate,
      ], () => lowpass(signal, low, sampleRate: rate));
      final parts = [for (var i = from(0, 4); i > 0; i--) upTo(1)];
      await same('synth', 'additive', [
        low,
        0.01,
        parts,
        rate,
      ], () => additive(low, 0.01, parts, sampleRate: rate));
    }
  });

  Layer layer() => Layer(
    Tone(
      pick(Wave.values),
      duty: 0.1 + upTo(0.8),
      pitch: Pitch(
        hz: [for (var i = from(1, 4); i > 0; i--) 30 + upTo(4000)],
        glide: chance(30) ? upTo(0.1) : 0,
        vibratoSemitones: chance(30) ? upTo(2) : 0,
        vibratoHz: upTo(12),
        arpRatio: chance(30) ? 0.5 + upTo(2) : 1,
        arpAt: upTo(0.1),
        jumpSemitones: chance(30) ? upTo(8) : 0,
        jumpEvery: 0.005 + upTo(0.05),
        repeat: chance(30) ? 0.02 + upTo(0.1) : 0,
      ),
    ),
    Shape(
      attack: chance(20) ? 0 : upTo(0.05),
      hold: chance(20) ? 0 : upTo(0.1),
      punch: chance(30) ? upTo(1) : 0,
      decay: 0.01 + upTo(0.2),
      curve: 1 + upTo(8),
    ),
    filter: Filter(
      chance(25) ? null : pick(FilterKind.values),
      hz: [for (var i = from(1, 3); i > 0; i--) 50 + upTo(9000)],
      resonance: 0.3 + upTo(5),
    ),
    grit: Grit(
      ringHz: chance(25) ? upTo(900) : 0,
      crushBits: chance(25) ? 2 + upTo(8) : 0,
      grainRate: chance(25) ? 10 + upTo(200) : 0,
      grainSeconds: 0.001 + upTo(0.005),
    ),
    gain: 0.1 + upTo(1),
    delay: chance(30) ? upTo(0.1) : 0,
  );

  test('the same bytes of made-up sound effects', () async {
    for (var round = 0; round < rounds * 3; round++) {
      final sound = Sfx(
        'made_up',
        [for (var i = from(1, 4); i > 0; i--) layer()],
        seed: random.nextInt(1 << 32),
        sampleRate: pick([22050, 44100]),
        peak: 0.1 + upTo(0.9),
      );
      final bytes = wavBytes(renderSfx(sound), sampleRate: sound.sampleRate);
      expect(
        '${sha256.convert(bytes)}',
        await ask(['sound', sound.toJson()]),
        reason: 'seed $seed: ${jsonEncode(sound.toJson())}',
      );
    }
  });

  /// Runs both on the same folder, one after the other, and compares the exit
  /// code, the words and every file.
  Future<int> command(
    List<String> words,
    void Function(Directory world) fill,
  ) async {
    final world = Directory('${temp.path}/world');
    Map<String, String> files() => {
      for (final file in world.listSync(recursive: true).whereType<File>())
        file.path: file.path.endsWith('.wav')
            ? '${sha256.convert(file.readAsBytesSync())}'
            : file.readAsStringSync(),
    };
    void renew() {
      if (world.existsSync()) world.deleteSync(recursive: true);
      fill(world..createSync());
    }

    renew();
    final wanted = await ask(['cli', words]);
    final wantedFiles = files();
    final before = files()..removeWhere((path, _) => !path.contains('/in'));
    renew();
    final out = StringBuffer();
    final code = runMusicTheory(words, out: out, err: StringBuffer());
    final reason = 'seed $seed: $words\n$before';
    // Each has its own help.
    final text = words.contains('--help') ? (wanted! as List)[1] : '$out';
    expect([code, text], wanted, reason: reason);
    expect(files(), wantedFiles, reason: reason);
    return code;
  }

  test('the same recipes', () async {
    final codes = <int>[];
    for (var round = 0; round < rounds; round++) {
      final recipe = {
        'key': pick(chance(80) ? _notes.sublist(0, 4) : _notes),
        'mode': pick(chance(80) ? _modes.sublist(0, 8) : _modes),
        'tempo_bpm': chance(50) ? from(60, 240) : 60 + upTo(180),
        'progression': [
          for (var i = from(1, 5); i > 0; i--)
            if (chance(97)) from(1, 7) else 8,
        ],
        'bars': chance(95) ? from(1, 4) : 0,
        'seed': random.nextInt(1 << 32),
        'waveform': pick(['sine', 'triangle', 'square', 'saw']),
        'degrade': chance(40) ? 0.0 : upTo(1.2),
        'sample_rate': pick([22050, 8000, 11025]),
      }..removeWhere((_, _) => chance(15));
      if (chance(3)) recipe['tempo'] = 90;
      if (chance(3)) recipe['waveform'] = "it's";
      final text = chance(97) ? jsonEncode(recipe) : pick(['[]', '', '{', '3']);
      final old = pick(['{"a.wav": {"x": 1.50, "ż": null}}', '{}', '[]']);
      final folder = '${temp.path}/world';
      codes.add(
        await command(
          [
            'render',
            ...['--recipe', '$folder/in.json', '--out', '$folder/new//b.wav'],
            if (chance(60))
              '--manifest=$folder/${pick(['in', 'x/m'])}.manifest',
            if (chance(30)) ...['--degrade', pythonFixed(upTo(1), 3)],
          ],
          (world) {
            File('${world.path}/in.json').writeAsStringSync(text);
            File('${world.path}/in.manifest').writeAsStringSync(old);
          },
        ),
      );
    }
    expect(codes.toSet(), {0, 1});
    if (Platform.environment.containsKey('SHOW')) {
      stdout.writeln(
        '${codes.where((code) => code == 0).length} of ${codes.length}',
      );
    }
  });

  String bar(String voice, int eighths) {
    final found = <String>[];
    var left = eighths;
    while (left > 0) {
      final length = voice == 'drums' ? 1 : min(left, from(1, 4));
      left -= length;
      final note = '${pick(['C', 'D#', 'Eb', 'G'])}${from(2, 5)}';
      found.add(switch (voice) {
        'drums' => pick(['k', 's', 'h', '.']),
        _ when length == 2 && chance(50) => note,
        _ => '${chance(80) ? note : '-'}/${pythonGeneral(length / 2)}',
      });
    }
    if (chance(1)) found.add(pick(['C4', 'x', 'k', 'H4/1', 'C4/0', '/']));
    return found.join(' ');
  }

  String score() {
    final (beats, unit) = pick([(4, 4), (3, 4), (6, 8), (2, 2), (5, 4)]);
    final eighths = beats * 8 ~/ unit;
    final sections = ['A', 'B', 'C'].sublist(0, from(1, 3));
    final order = [for (var i = from(1, 3); i > 0; i--) pick(sections)];
    final lines = [
      '# made up',
      'title  a made up ż tune ',
      'meter $beats/$unit',
      'tempo ${chance(70) ? from(90, 240) : pythonFixed(90 + upTo(99), 2)}',
      'seed ${random.nextInt(9999)}',
      'rate ${pick([22050, 8000])}',
      'voice low wave=${pick(['triangle', 'saw', 'sine', 'square'])}',
      'voice high vel=${pythonFixed(0.1 + upTo(0.9), 2)}',
      'voice drums noise vel=0.25',
      for (final name in sections) ...[
        '',
        'section $name bars=2',
        for (final voice in ['low', 'high', 'drums'])
          if (chance(80))
            '$voice: ${bar(voice, eighths)} | ${bar(voice, eighths)}',
      ],
      if (chance(70)) ['play', ...order].join(' '),
    ];
    if (chance(25)) {
      final at = random.nextInt(lines.length);
      if (chance(50)) {
        lines.removeAt(at);
      } else {
        lines.insert(
          at,
          pick([
            'tempo 0', 'meter 4/3', 'meter x', 'play Z', 'voice low', 'play', //
            'voice',
            'voice x wave=noise',
            'voice y loud',
            'section A bars=1', //
            'section D', 'high: C4/1', 'nobody: C4/1', "it's", 'seed -1', //
            'rate 0', 'voice z noise wave=saw', 'tempo nan', 'vel=', 'seed 1.5',
          ]),
        );
      }
    }
    return lines.join(pick(['\n', '\n', '\r\n']));
  }

  test('the same scores', () async {
    final codes = <int>[];
    for (var round = 0; round < rounds * 2; round++) {
      final text = score();
      final folder = '${temp.path}/world';
      codes.add(
        await command([
          'render',
          ...['--score', '$folder/in.txt', '--out', '$folder/b.wav'],
          ...['--man', '$folder/m.json'],
          if (chance(3)) '--degrade=0.5',
        ], (world) => File('${world.path}/in.txt').writeAsStringSync(text)),
      );
    }
    expect(codes.toSet(), {0, 1});
    if (Platform.environment.containsKey('SHOW')) {
      stdout.writeln(
        '${codes.where((code) => code == 0).length} of ${codes.length}',
      );
    }
  });

  test('the same command lines', () async {
    final folder = '${temp.path}/world';
    for (final words in <List<String>>[
      [],
      ['list'],
      ['list', 'x'],
      ['nothing'],
      ['--help'],
      ['sfx', '--help'],
      ['explain'],
      ['explain', 'all'],
      ['explain', "it's"],
      ['demo', 'comma'],
      ['demo', 'all', '--out', folder],
      ['demo', 'comma', '--out', '$folder/in.json/x'],
      ['render', '--out', '$folder/a.wav'],
      ['render', '--recipe', 'a', '--score', 'b', '--out', '$folder/a.wav'],
      ['render', '--recipe', '$folder/no.json', '--out', '$folder/a.wav'],
      ['render', '--score', '$folder/no.txt', '--out', '$folder/a.wav'],
      ['render', '--recipe', '$folder/in.json', '--out', '$folder/in'],
      ['sfx'],
      ['sfx', '--out', folder, '--sample-rate', '8000'],
      ['sfx', '--out', folder, '--sample-rate', 'x'],
      ['sfx', '--out', folder, '--only', 'boom'],
      ['sfx', '--out', folder, '--only', 'dodge', '--only=fizzle'],
      ['sfx', '--out', '$folder/./', '--only', 'dodge', '--only', 'dodge'],
      ['sfx', '--out', '$folder/all', '--sample-rate', '22050'],
    ]) {
      await command(words, (world) {
        File('${world.path}/in.json').writeAsStringSync('{"bars": 1}');
        Directory('${world.path}/in').createSync();
      });
    }
  });
}
