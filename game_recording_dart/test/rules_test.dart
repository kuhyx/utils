/// What only this twin does: one line where Python has a traceback, and the
/// entry of a game as a library.
library;

import 'dart:convert';
import 'dart:io';

import 'package:game_recording/game_recording.dart';
import 'package:game_recording/src/library.dart';
import 'package:game_recording/src/moments.dart';
import 'package:test/test.dart';

import 'support.dart';
import 'twin_program.dart' as demo;

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('recording-rules-'));
  tearDown(() => temp.deleteSync(recursive: true));

  Future<(int, String, String)> run(
    List<String> argv, [
    Map<String, String> environment = const {},
  ]) async {
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = await runGameRecording(
      argv,
      demo.config,
      out: out,
      err: err,
      environment: {'HOME': temp.path, ...environment},
    );
    return (code, '$out', '$err');
  }

  test('a field of a moment never replaces its kind or its label', () {
    final row = {'event': 'demo_x', 'kind': 'k', 'label': 'l', 'z': 1};
    expect(classify([row], demo.config.moments).single, {
      ...{'kind': 'demo_x', 'label': 'demo_x', 'event': 'demo_x'},
      ...{'seq': null, 'ms': null, 'z': 1},
    });
  });

  test('bad arguments end with 2 and the usage', () async {
    for (final argv in [
      <String>[], ['x'], ['wrap'], ['wrap', '--'], ['finalize'], //
      ['wrap', '--fps', '0', '--', 'game'], ['open', 'one'], ['list', '--x'],
    ]) {
      final (code, out, err) = await run(argv);
      expect((code, out), (2, ''), reason: '$argv');
      expect(err, allOf(startsWith('usage: '), contains('\nerror: ')));
    }
    final (code, out, err) = await run(['--help']);
    expect((code, err), (0, ''));
    expect(out, contains('--max-seconds S'));
  });

  test('broken files are one line', () async {
    final folder = Directory('${temp.path}/data/demo_binaries/feedback')
      ..createSync(recursive: true);
    final own = Directory('${folder.path}/recordings')..createSync();
    final meta = File('${own.path}/a.rec.json');
    for (final text in ['', '{broken', '[]', '{}', '{"session": "a"}']) {
      meta.writeAsStringSync(text);
      File('${own.path}/a.events.json').writeAsStringSync(text);
      for (final argv in [
        ['finalize', meta.path],
        ['latest'],
        ['list'],
        ['open', '1', '--dry-run'],
      ]) {
        final (code, out, err) = await run(argv);
        expect((code, out), (1, ''), reason: '$argv $text');
        expect(err.trim().split('\n'), hasLength(1), reason: '$argv $text');
        expect(err, isNot(contains('Exception')));
      }
    }
    final (code, _, err) = await run(['finalize', '${own.path}/none']);
    expect((code, err.trim().split('\n').length), (1, 1));
  });

  test('recordings of the same moment sort by name', () {
    final at = DateTime(2027);
    for (final name in ['2', '3', '1']) {
      File('${temp.path}/$name.events.json')
        ..writeAsStringSync(jsonEncode({'session': name}))
        ..setLastModifiedSync(at);
    }
    expect(newest(temp.path, '')['session'], '3');
    expect(
      [for (final file in recordings(temp.path)) file.path.split('/').last[0]],
      ['3', '2', '1'],
    );
  });

  test('a game that is not there ends with 127', () async {
    final (code, _, err) = await run(
      ['wrap', '--', '/none/game'],
      {'PATH': '/usr/bin'},
    );
    expect((code, err), (127, 'record: off (no DISPLAY)\n'));
  });

  test('without xdotool there is no window and the game goes on', () async {
    await compileTwin('${temp.path}/twin');
    fakePrograms('${temp.path}/bin', {'game': 'screen.py'});
    final done = await Process.run(
      '${temp.path}/twin',
      ['wrap', '--', 'game', '--', '--dev'],
      environment: {
        'PATH': '${temp.path}/bin',
        'HOME': temp.path,
        'WORLD': temp.path,
        'DISPLAY': ':99',
        'PLAY': '["sleep 1", "exit 8"]',
      },
      includeParentEnvironment: false,
    );
    expect(
      (done.exitCode, done.stderr),
      (8, 'record: no game window found, not recording\n'),
    );
  });

  test('a chapter copy that fails leaves no file behind', () async {
    final own = Directory('${temp.path}/f/recordings')
      ..createSync(recursive: true);
    await compileTwin('${temp.path}/twin');
    fakePrograms('${temp.path}/bin', {
      'ffmpeg': 'probe.sh',
      'ffprobe': 'probe.sh',
    });
    File('${own.path}/a.mkv').writeAsStringSync(
      '0.5\n{"format": {"start_time": "0.5", "duration": "9.0"}}\n'
      '{"packets": [{"pts_time": "9.0"}]}\n',
    );
    File('${temp.path}/f/feedback.jsonl').writeAsStringSync(
      '{"event": "recording_sync", "session": "a", "ms": 0, "unix": 10.0}\n'
      '{"event": "buy", "session": "a", "ms": 2000, "seq": 1}\n',
    );
    final meta = File('${own.path}/a.rec.json')
      ..writeAsStringSync(
        jsonEncode({
          ...{'session': 'a', 't0_unix': 10.0, 'video': 'a.mkv'},
          'feedback': '${temp.path}/f/feedback.jsonl',
        }),
      );
    final done = await Process.run(
      '${temp.path}/twin',
      ['finalize', meta.path],
      environment: {'PATH': '${temp.path}/bin', 'CALLS': '${temp.path}/calls'},
      includeParentEnvironment: false,
    );
    expect((done.exitCode, done.stdout), (1, ''));
    expect(done.stderr, 'error: ffmpeg ended with 4: no space left\n');
    expect(own.listSync().map((file) => file.path.split('/').last).toSet(), {
      'a.mkv',
      'a.rec.json',
    });
  });
}
