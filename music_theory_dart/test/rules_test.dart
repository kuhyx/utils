import 'dart:io';

import 'package:music_theory/music_theory.dart';
import 'package:test/test.dart';

void main() {
  late Directory world;
  setUp(() => world = Directory.systemTemp.createTempSync('music-'));
  tearDown(() => world.deleteSync(recursive: true));

  (int, String, String) run(List<String> words) {
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = runMusicTheory(words, out: out, err: err);
    return (code, '$out', '$err');
  }

  test('a broken file is one line, and nothing is written', () {
    final recipe = File('${world.path}/a.json');
    for (final text in ['{', '{"bars": "x"}', '{"key": 3}']) {
      recipe.writeAsStringSync(text);
      final (code, out, err) = run([
        'render',
        ...['--recipe', recipe.path, '--out', '${world.path}/a.wav'],
      ]);
      expect((code, out), (1, ''), reason: text);
      expect(err, allOf(startsWith('error: '), hasLength(lessThan(200))));
      expect('\n'.allMatches(err), hasLength(1), reason: err);
    }
    expect(world.listSync(), hasLength(1));
  });

  test('a file that is not there is one line', () {
    final gone = '${world.path}/gone';
    final (code, _, err) = run(['render', '--score', gone, '--out', 'a.wav']);
    expect((code, err), (1, 'error: cannot read $gone as text\n'));
  });

  test('bad arguments end with 2 and the usage', () {
    final (code, out, err) = run(['sfx', '--out', 'x', '--only', 'boom']);
    expect((code, out), (2, ''));
    expect(err, contains("invalid choice: 'boom'"));
    expect(err, startsWith('usage: '));
  });

  test('other entries of a manifest stay', () {
    final manifest = File('${world.path}/MANIFEST.json')
      ..writeAsStringSync('{"old.wav": {"seconds": 1.0}}');
    final (code, _, _) = run(['sfx', '--out', world.path, '--only', 'dodge']);
    expect(code, 0);
    final text = manifest.readAsStringSync();
    expect(text, allOf(contains('"old.wav"'), contains('"dodge.wav"')));
    expect(text, contains('"seconds": 1.0'));
  });

  test('a WAV file is read as it was written', () {
    final path = '${world.path}/a.wav';
    final signal = oscillator(440, 0.01);
    writeWav(path, signal, sampleRate: 8000);
    final (signal: found, :sampleRate) = readWav(path);
    expect(sampleRate, 8000);
    for (var i = 0; i < signal.length; i++) {
      expect(found[i], closeTo(signal[i], 1 / 32767));
    }
  });

  test('no sound effect is silent or too loud', () {
    for (final name in sfxPresets.keys) {
      expect(peakOf(renderSfx(sfxPreset(name))), inInclusiveRange(0.5, 1));
    }
  });
}
