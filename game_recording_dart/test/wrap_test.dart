/// Plays the same made-up games under both twins: same words, same calls of
/// the recorders, same files and the exit code of the game.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support.dart';

/// One play. [play] are the steps of the game, see `fakes/screen.py`.
class Scene {
  const Scene(
    this.play, {
    this.words = const ['--session', '1600000000-run-beef'],
    this.game = const ['game', '--path', 'x y', '--', '--dev'],
    this.env = const {},
    this.signal,
  });

  final List<String> play;
  final List<String> words;
  final List<String> game;
  final Map<String, String> env;

  /// Goes to the recorder as soon as the game is ready for it.
  final ProcessSignal? signal;
}

const Map<String, String> _grab = {'DEMO_RECORDER_BACKEND': 'x11grab'};

const Map<String, Scene> scenes = {
  'one part of gsr': Scene([
    'sleep 0.3', 'window 640 480', 'start 1', 'sync', 'exit 5', //
  ]),
  'the window hides, comes back and grows': Scene([
    'window 640 480', 'start 1', 'sync', 'window', 'end 1', 'sleep 0.3', //
    'window 640 480', 'start 2', 'window 800 600', 'end 2', 'start 3', //
    'exit 0',
  ]),
  'gsr does not start': Scene(
    [
      'window 640 480', 'start 1', 'sync', 'sleep 1.2', 'window', 'end 1', //
      'window 640 480', 'start 2', 'sleep 1.2', 'exit 0', //
    ],
    env: {'GSR': 'broken'},
  ),
  'gsr dies three times': Scene(
    [
      'window 640 480', 'start 1', 'sync', 'start 4', 'sleep 1.2', 'exit 7', //
    ],
    env: {'GSR': 'dies'},
  ),
  'gsr ignores SIGINT': Scene(
    [
      'window 640 480', 'start 1', 'sync', 'exit 0', //
    ],
    env: {'GSR': 'deaf'},
  ),
  'x11grab of an odd window on the CPU': Scene(
    ['window 641 481', 'start 1', 'sync', 'sleep 1.2', 'exit 0'],
    words: ['--session', 'odd', '--fps', '120', '--audio', 'some.monitor'],
    env: {..._grab, 'ENCODERS': 'libx264', 'DEMO_RECORDER_NICE': '3'},
  ),
  'x11grab of a large window, silent': Scene(
    [
      'window 3840 2160', 'start 1', 'sync', 'sleep 1.2', 'exit 0', //
    ],
    words: ['--session', 'odd', '--audio', 'lavfi'],
  ),
  'ffmpeg dies three times': Scene(
    [
      'window 640 480', 'sleep 6', 'exit 4', //
    ],
    env: {..._grab, 'GRAB': 'broken'},
  ),
  'no encoder': Scene(
    [
      'window 640 480', 'sleep 2', 'exit 3', //
    ],
    env: {..._grab, 'ENCODERS': ''},
  ),
  'no window': Scene(['sleep 1', 'exit 3']),
  'no telemetry': Scene(['window 640 480', 'start 1', 'exit 0']),
  'the game is stopped after a while': Scene(
    ['window 640 480', 'start 1', 'sync'],
    words: ['--session', 'x', '--max-seconds', '0.5'],
  ),
  'SIGTERM goes to the game': Scene([
    'window 640 480', 'start 1', 'sync', 'trap', //
  ], signal: ProcessSignal.sigterm),
  'SIGHUP goes to the game': Scene([
    'window 640 480', 'start 1', 'sync', 'trap', //
  ], signal: ProcessSignal.sighup),
  'a session and a folder of the game win': Scene(
    ['window 640 480', 'start 1', 'sync', 'exit 0'],
    game: [
      ...['game', '--', '--dev', '--session-id=own'],
      '--feedback-dir=ROOT/else//where/',
    ],
  ),
  'a new session, forced': Scene(
    ['window 640 480', 'start 1', 'sync', 'exit 0'],
    words: ['--force'],
    game: ['game'],
    env: {'DEMO_BINARIES': 'ROOT/binaries', 'DEMO_BOT': '1'},
  ),
  'off: no --dev': Scene(['exit 6'], game: ['game', '--', 'x']),
  'off: a bot': Scene(['exit 6'], env: {'DEMO_BOT': '1'}),
  'off: a feedback folder': Scene(['exit 6'], env: {'DEMO_FEEDBACK_DIR': 'x'}),
  'off: no display': Scene(['exit 6'], env: {'DISPLAY': ''}),
  'off: headless': Scene(
    ['exit 6'],
    game: ['game', '--display-driver', 'headless', '--', '--dev'],
  ),
  'off: SIGTERM goes to the game': Scene(
    ['trap'],
    game: ['game'],
    signal: ProcessSignal.sigterm,
  ),
  'off: the game has its own signals': Scene(
    [],
    game: ['sh', '-c', r'/usr/bin/grep SigIgn /proc/self/status; kill -9 $$'],
  ),
};

/// The time of this test, in the seconds of a wall clock, and a new session.
final RegExp _now = RegExp(r'1[7-9]\d{8}\.\d+|1[7-9]\d{8}-run-[0-9a-f]{4}');

/// Why a file cannot be read: each twin has its own words.
final RegExp _why = RegExp('(?<=could not build the timeline: ).*');

void main() {
  late Directory temp;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('recording-wrap-');
    await compileTwin('${temp.path}/twin');
    fakePrograms('${temp.path}/bin', {
      for (final name in [
        'game', 'xdotool', 'ffmpeg', 'ffprobe', 'gpu-screen-recorder', //
      ])
        name: 'screen.py',
    });
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  Future<List<Object>> watch(Scene scene, String twin, Directory world) async {
    world.createSync(recursive: true);
    String here(String text) => text.replaceAll('ROOT', world.path);
    final argv = [
      ...['wrap', ...scene.words, '--', ...scene.game.map(here)],
    ];
    final process = await Process.start(
      twin == 'py' ? pythonPath : '${temp.path}/twin',
      [if (twin == 'py') 'test/twin_program.py', ...argv],
      environment: {
        ...pythonModules,
        'PATH': '${temp.path}/bin',
        'HOME': world.path,
        'WORLD': world.path,
        'DISPLAY': ':99',
        'ENCODERS': 'h264_nvenc libx264',
        'PLAY': jsonEncode(scene.play),
        'DEMO_X': 'it is here',
        for (final MapEntry(:key, :value) in scene.env.entries)
          key: here(value),
      },
      includeParentEnvironment: false,
    );
    final out = process.stdout.transform(utf8.decoder).join();
    final err = process.stderr.transform(utf8.decoder).join();
    if (scene.signal case final ProcessSignal signal) {
      final state = File('${world.path}/state');
      while (!state.existsSync() ||
          !state.readAsStringSync().contains('ready')) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      process.kill(signal);
    }
    final code = await process.exitCode;
    File('${world.path}/pid').deleteIfThere();
    String plain(String text) => text
        .replaceAll(world.path, 'ROOT')
        .replaceAll(_now, 'NOW')
        .replaceAll(_why, 'WHY');
    return [
      code,
      plain(await out),
      plain(await err),
      for (final MapEntry(:key, :value) in filesOf(
        world,
      ).entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
        '${plain(key)}: ${plain(value)}',
    ];
  }

  test('a game is recorded by both twins the same way', () async {
    final all = [
      for (final (i, scene) in scenes.values.indexed)
        for (final twin in ['py', 'dart'])
          watch(scene, twin, Directory('${temp.path}/$twin/$i')),
    ];
    final seen = await Future.wait(all);
    for (final (i, name) in scenes.keys.indexed) {
      if (Platform.environment.containsKey('SHOW')) {
        stdout.writeln('== $name\n${seen[2 * i + 1].take(3).join('\n')}');
      }
      expect(seen[2 * i + 1], seen[2 * i], reason: name);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}

extension on File {
  void deleteIfThere() {
    if (existsSync()) deleteSync();
  }
}
