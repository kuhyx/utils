/// Gives the same command lines, telemetry and films to both twins: same
/// answers, same calls of ffmpeg, same files.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:game_recording/src/encoder.dart';
import 'package:game_recording/src/gsr.dart';
import 'package:game_recording/src/timeline.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'support.dart';

const List<String> _names = [
  'session_start', 'hub_open', 'pause_close', 'quit', 'session_end', //
  'buy', 'buy', 'game_start', 'command', 'game_end', 'annotation', //
  'engine_error', 'engine_error', 'hitch', 'hitch', 'hitch', 'demo_wave', //
  'milestone', 'noise', '',
];
const List<Object?> _values = [
  '', 'two words', 'a=b;c#d\\e\nf', 'Żółw 😀', "it's", 0, 7, -3, 2.5, 1e-7, //
  1e22, 12.0, true, false, null, <Object?>[], <Object?>['a', 1, null, 2.0], //
  <String, Object?>{'x': 1, 'y': 'ó'},
];
const List<String> _fields = [
  'buff', 'bought', 'cost', 'loadout', 'men', 'seed', 'order', 'pos', //
  'paused_s', 'reason', 'elapsed_s', 'outcome', 'message', 'line', 'cause', //
  'image', 'marks', 'game', 'frame', 'other',
];

void main() {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '300');
  final random = Random(seed);
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  bool chance(int percent) => random.nextInt(100) < percent;
  double upTo(num most) => random.nextDouble() * most;

  late Directory temp;
  late Process python;
  late StreamIterator<String> answers;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('recording-twin-');
    await compileTwin('${temp.path}/twin');
    fakePrograms('${temp.path}/bin', {
      'ffmpeg': 'probe.sh',
      'ffprobe': 'probe.sh',
      'mpv': 'player.sh',
    });
    python = await Process.start(pythonPath, [
      'test/twin_program.py',
    ], environment: pythonModules);
    unawaited(stderr.addStream(python.stderr));
    answers = StreamIterator(
      python.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
  });

  tearDownAll(() async {
    await python.stdin.close();
    temp.deleteSync(recursive: true);
  });

  Future<List<Object?>> ask(Map<String, Object?> call) async {
    python.stdin.writeln(jsonEncode(call));
    expect(await answers.moveNext(), isTrue, reason: 'Python ended');
    return jsonDecode(answers.current) as List<Object?>;
  }

  test('the command lines of ffmpeg and gsr are the same', () async {
    for (var round = 0; round < rounds; round++) {
      final spec = Spec(
        windowId: random.nextInt(1 << 30),
        fps: 1 + random.nextInt(240),
        t0: 1.8e9 + upTo(1e6),
        out: pick(['/a/b.mkv', '/a b/ó.part2.mkv']),
        audio: pick(['default', 'lavfi', 'alsa_output.x.monitor']),
        display: pick([':0', ':99.0']),
        width: 64 + random.nextInt(4000),
        height: 64 + random.nextInt(2400),
      );
      final shift = upTo(4000) - 2000;
      final text = pick([
        'monotonic\trealtime\n12\t${random.nextInt(1 << 31)}123456\n',
        'monotonic\trealtime\n12\t17', 'a\tb\n', '1\t2\t3\n', '\n', //
        'a=b;c#d\\e\nf',
      ]);
      final first = parseFirstFrame(text);
      expect(
        [
          grabCommand(spec, nvenc),
          grabCommand(spec, x264),
          gsrCommand(spec),
          shiftCommand('a b.mkv', 'c.mkv', shift),
          [escapeMeta(text), if (first == null) 'None' else pythonFloat(first)],
        ],
        await ask({
          'spec': {
            'window_id': spec.windowId,
            'fps': spec.fps,
            't0_unix': spec.t0,
            'out': spec.out,
            'audio': spec.audio,
            'display': spec.display,
            'width': spec.width,
            'height': spec.height,
          },
          'shift': shift,
          'text': text,
        }),
      );
    }
  });

  /// Runs both twins, each in a folder of its own that [fill] made, and
  /// compares all that one can see. Whether Python did its work.
  Future<bool> same(
    void Function(Directory world) fill,
    List<List<String>> Function(String root) lines, {
    Map<String, String> env = const {},
  }) async {
    final worlds = [
      for (final twin in ['py', 'dart']) Directory('${temp.path}/$twin/w'),
    ];
    for (final world in worlds) {
      if (world.existsSync()) world.deleteSync(recursive: true);
      world.createSync(recursive: true);
    }
    fill(worlds.first);
    await Process.run('cp', [
      ...['-a', '${worlds.first.path}/.', worlds.last.path],
    ]);
    // The paths of the twins differ, also inside rec.json.
    for (final file in worlds.last.listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.rec.json')) continue;
      file.writeAsStringSync(
        file.readAsStringSync().replaceAll(worlds.first.path, worlds.last.path),
      );
    }
    var worked = true;
    for (var i = 0; i < lines('').length; i++) {
      final seen = <List<Object?>>[];
      for (final (twin, world) in worlds.indexed) {
        final argv = lines(world.path)[i];
        final around = {
          'PATH': '${temp.path}/bin',
          'HOME': world.path,
          'TZ': 'Europe/Warsaw',
          'CALLS': '${world.path}/calls',
          ...env,
        };
        final List<Object?> answer;
        if (twin == 0) {
          answer = await ask({'argv': argv, 'env': around});
        } else {
          final done = await Process.run(
            '${temp.path}/twin',
            argv,
            environment: around,
            includeParentEnvironment: false,
            stdoutEncoding: utf8,
            stderrEncoding: utf8,
          );
          answer = [done.exitCode, done.stdout, done.stderr];
        }
        seen.add([
          for (final part in answer)
            if (part is String) part.replaceAll(world.path, 'ROOT') else part,
        ]);
      }
      final [expected, got] = seen;
      final why = 'SEED=$seed ${lines('ROOT')[i]}\n$expected\n$got';
      if ('${expected[0]}'.startsWith('crash')) {
        worked = false;
        expect(got[0], 1, reason: why);
        expect('${got[2]}'.trim().split('\n'), hasLength(1), reason: why);
        expect(got[2], isNot(contains('Unhandled')), reason: why);
      } else if (expected[0] == 2) {
        expect(got[0], 2, reason: why);
      } else {
        expect(got, expected, reason: why);
      }
    }
    if (worked) {
      expect(unlike(worlds.last, worlds.first), isEmpty, reason: 'SEED=$seed');
    }
    return worked;
  }

  Map<String, Object?> entry(String session, int ms) {
    final name = pick(_names);
    return {
      if (!chance(3)) 'event': name,
      'session': chance(95) ? session : 'other',
      if (chance(90)) 'seq': random.nextInt(50),
      'ms': chance(95) ? ms : ms + 0.5,
      if (chance(30)) 'tag': pick(['v1', 'próba']),
      if (name == 'session_start' && chance(90))
        'time': pick([
          '2026-11-11T12:00:00', '2026-07-01T12:00:00.25', //
          '2026-10-25T02:30:00', '2026-11-11T12:00:00+05:30',
          '2026-11-11T12:00:00Z', '2026-11-11 12:00',
        ]),
      if (name == 'engine_error')
        'kind': pick(['error', 'script_error', 'warning', null]),
      if (name == 'hitch' && chance(90))
        'dur_ms': pick<num>([40, 120, 88.5, 300]),
      for (final field in _fields)
        if (chance(20)) field: pick(_values),
      if (chance(20)) 'message': 'Żó😀' * random.nextInt(40),
    };
  }

  void film(File file, double start, double length, {required bool sound}) {
    String time(double at) => at.toStringAsFixed(6);
    final format = {
      if (chance(90)) 'start_time': time(start),
      if (chance(50)) 'duration': time(length),
    };
    final packets = [
      for (var i = random.nextInt(4); i > 0; i--)
        {
          'pts_time': time(start + upTo(length)),
          if (sound) 'duration_time': '0.021',
        },
      {'duration_time': '9.0'},
    ];
    final lines = [
      '$start',
      jsonEncode({'format': format}),
      jsonEncode({'packets': packets}),
    ];
    final broken = random.nextInt(60);
    if (broken < 3) lines[broken] = 'FAIL';
    file.writeAsStringSync('${lines.join('\n')}\n');
  }

  test('the timeline, the chapters and the lists are the same', () async {
    var worked = 0;
    for (var round = 0; round < rounds; round++) {
      final sessions = ['1794396071-run-1a2b', '1794396099-run-00ff'];
      final good = await same(
        (world) {
          final own = '${world.path}/data/demo_binaries/feedback';
          Directory('$own/recordings').createSync(recursive: true);
          final log = StringBuffer();
          for (final (i, session) in sessions.indexed) {
            final unix = 1794394800 + upTo(20);
            var ms = random.nextInt(300);
            final sync = {
              'event': 'recording_sync',
              'session': session,
              'ms': ms,
              if (chance(50))
                'unix_us': (unix * 1000000).round()
              else
                'unix': chance(80) ? unix : '$unix',
            };
            if (chance(85)) log.writeln(jsonEncode(sync));
            for (var n = random.nextInt(25); n > 0; n--) {
              ms += pick([0, 1, 16, 900, 2500]);
              log.writeln(jsonEncode(entry(session, ms)));
              if (chance(4)) log.writeln(pick(['{broken', '[1]', '', '7']));
            }
            final parts = [
              for (var n = 1; n <= 1 + random.nextInt(3); n++)
                if (n == 1) '$session.mkv' else '$session.part$n.mkv',
            ];
            var at = upTo(0.1);
            final firsts = <String, double>{};
            for (final part in parts) {
              final length = upTo(15);
              if (!chance(5)) {
                film(
                  File('$own/recordings/$part'),
                  chance(3) ? 0.5 : double.parse(at.toStringAsFixed(3)),
                  length,
                  sound: chance(50),
                );
              }
              if (chance(40)) firsts[part] = unix + (chance(50) ? at : at + 3);
              at += length + upTo(5);
            }
            File('$own/recordings/$session.rec.json').writeAsStringSync(
              jsonEncode({
                'session': session,
                't0_unix': unix,
                'video': parts.first,
                if (chance(90)) 'parts': parts,
                'feedback': '$own/feedback.jsonl',
                if (chance(90)) 'encoder': 'h264_nvenc',
                if (chance(80)) 'first_frame_unix': firsts,
                'round': i,
              }),
            );
          }
          File('$own/feedback.jsonl').writeAsStringSync('$log');
        },
        (root) {
          final own = '$root/data/demo_binaries/feedback/recordings';
          return [
            for (final session in sessions)
              ['finalize', '$own/$session.rec.json'],
          ];
        },
      );
      if (!good) continue;
      worked++;
      // The newest is the one that both wrote last.
      final number = '${random.nextInt(12)}';
      final session = pick(sessions);
      final later = Directory('${temp.path}/made');
      if (later.existsSync()) later.deleteSync(recursive: true);
      await Process.run('cp', ['-a', '${temp.path}/py/w', later.path]);
      File('${later.path}/calls').deleteSync();
      await same(
        (world) => Process.runSync('cp', [
          ...['-a', '${later.path}/.', world.path],
        ]),
        (root) => [
          ['latest'],
          ['list', '--dir=$root/data/demo_binaries/feedback/recordings/'],
          ['latest', '--session', sessions[0].substring(0, 9)],
          ['open', '--dry-run'],
          ['open', number, '--dry', '--session', session],
          ['open', number],
          ['latest', '--session', 'none'],
          ['list', '--dir', '$root/none'],
          ['open', 'x'],
        ],
      );
    }
    expect(worked, greaterThan(rounds ~/ 3));
  }, timeout: const Timeout(Duration(minutes: 20)));
}
