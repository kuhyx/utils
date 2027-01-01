import 'dart:io';

import 'package:game_recording/src/config.dart';
import 'package:game_recording/src/encoder.dart';
import 'package:game_recording/src/gsr.dart';
import 'package:game_recording/src/options.dart';
import 'package:game_recording/src/procs.dart';
import 'package:game_recording/src/window.dart';
import 'package:python_compat/python_compat.dart';

/// How long the game may take to show its window.
const Duration _windowWait = Duration(seconds: 30);

/// A window that went away may take a whole break to come back.
const Duration _returnWait = Duration(hours: 1);

/// So many short lives in a row, and a recorder is given up.
const int _shortLives = 3;

/// A part of gsr that ends sooner is a short life.
const Duration _shortLife = Duration(seconds: 5);

/// An ffmpeg that still runs after this records.
const Duration _settle = Duration(seconds: 1);

/// How long a recorder may take to finish its file.
const Duration _grace = Duration(seconds: 20);

/// The files of one recording.
class RecordingPaths {
  /// Names the files of [session] below [feedback].
  RecordingPaths(String feedback, this.session)
    : feedback = PythonPath(feedback).text;

  /// The id of the session.
  final String session;

  /// The folder of the telemetry.
  final String feedback;

  /// The folder of the recordings.
  String get folder => (PythonPath(feedback) / 'recordings').text;

  /// What the recorder tells `finalize`.
  String get meta => '$folder/$session.rec.json';

  /// What the recorders say.
  String get log => '$folder/$session.ffmpeg.log';

  /// The telemetry of the game.
  String get telemetry => '$feedback/feedback.jsonl';

  /// The name of part [number]; each return of the window makes one more.
  String part(int number) =>
      number == 1 ? '$session.mkv' : '$session.part$number.mkv';
}

/// The recorder beside [game], started again when the window of the game goes
/// away and comes back.
///
/// It ends with its window: one that is hidden (another workspace of i3), has a
/// new size or is a new one. Each run is a file on the same timeline; what
/// happens in between is in no file. When gsr does not start, x11grab does the
/// rest of the session.
class Recorder {
  /// Creates the recorder; [environment] names the display.
  Recorder(
    this.game,
    this.paths, {
    required this.options,
    required this.config,
    required this.usable,
    required this.environment,
    required this.say,
  }) : _backend = pickBackend(
         environment,
         options.audio,
         config,
         installed: gsrInstalled(),
       );

  /// The game.
  final Child game;

  /// Where it writes.
  final RecordingPaths paths;

  /// What the command line asks.
  final RunOptions options;

  /// The settings of the game.
  final Config config;

  /// The encoders of ffmpeg that work here.
  final Set<String> usable;

  /// The variables around the game.
  final Map<String, String> environment;

  /// Takes one line for the person.
  final void Function(String line) say;

  /// Whether it has given up.
  bool off = false;

  String _backend;
  Child? _child;

  /// The window of the running part.
  Window? _window;
  final List<String> _parts = [];
  double _t0 = 0;
  int _grabDeaths = 0;
  int _gsrDeaths = 0;

  /// The part that gsr records now, and since when.
  String? _gsrPart;
  final Stopwatch _gsrAge = Stopwatch();

  /// The unix time of the first frame of each part of gsr.
  final Map<String, double> _firstFrames = {};

  /// Ended parts of gsr. To put them on the timeline is work for the disk, so
  /// it waits for the end of the game.
  final List<String> _ended = [];

  /// The nice value; tests with little CPU set it to 0.
  String get _nice => environment[config.envName('RECORDER_NICE')] ?? '10';

  String _file(String name) => '${paths.folder}/$name';

  void _writeMeta(String encoder, Window window) {
    final meta = pythonJsonEncode({
      'session': paths.session,
      't0_unix': _t0,
      'video': _parts.first,
      'parts': _parts,
      'feedback': paths.telemetry,
      'encoder': encoder,
      'backend': _backend,
      'first_frame_unix': _firstFrames,
      'audio': options.audio,
      'fps': options.fps,
      'window': {
        'id': window.id,
        'width': window.width,
        'height': window.height,
      },
    }, indent: 1);
    File(paths.meta).writeAsStringSync('$meta\n');
  }

  Spec _spec(Window window, String name) => Spec(
    windowId: window.id,
    fps: options.fps,
    t0: _t0,
    out: _file(name),
    audio: options.audio,
    display: environment['DISPLAY'] ?? '',
    width: window.width,
    height: window.height,
  );

  Future<bool> _startGsr(Window window, String name) async {
    final spec = _spec(window, name);
    final part = await startGsr(spec, log: paths.log, nice: _nice);
    if (part == null) {
      say(
        'gpu-screen-recorder failed to start, using x11grab; see ${paths.log}',
      );
      _backend = 'x11grab';
      return false;
    }
    _child = part.child;
    // The timeline starts at the first frame, exactly.
    if (_parts.isEmpty) _t0 = part.first;
    _parts.add(name);
    _gsrPart = name;
    _firstFrames[name] = part.first;
    _gsrAge
      ..reset()
      ..start();
    _writeMeta('gsr-h264', window);
    say(
      'recording ${window.width}x${window.height} with gpu-screen-recorder '
      '-> ${spec.out}',
    );
    _grabDeaths = 0;
    return true;
  }

  Future<void> _startGrab(Window window, String name) async {
    final encoder = pickEncoder(usable);
    if (_parts.isEmpty) _t0 = secondsOf(DateTime.now());
    final spec = _spec(window, name);
    _parts.add(name);
    _writeMeta(encoder, window);
    final child = await Child.recorder(
      grabCommand(spec, encoder),
      log: paths.log,
      nice: _nice,
    );
    _child = child;
    if (!await child.endsWithin(_settle)) {
      say(
        'recording ${window.width}x${window.height} with $encoder '
        '-> ${spec.out}',
      );
      _grabDeaths = 0;
      return;
    }
    _child = null;
    _parts.removeLast();
    say('ffmpeg died at start, see ${paths.log}');
    off = ++_grabDeaths >= _shortLives;
  }

  Future<void> _startPart(Window window) async {
    final name = paths.part(_parts.length + 1);
    Directory(paths.folder).createSync(recursive: true);
    _window = window;
    if (_backend == 'gsr' && await _startGsr(window, name)) return;
    await _startGrab(window, name);
  }

  void _closePart() {
    if (_gsrPart case final String name) _ended.add(name);
    _gsrPart = null;
  }

  /// A gsr that always dies soon after its start is not worth another try.
  void _countLife() {
    if (_gsrPart == null) return;
    _gsrDeaths = _gsrAge.elapsed < _shortLife ? _gsrDeaths + 1 : 0;
    if (_gsrDeaths < _shortLives) return;
    say('gpu-screen-recorder keeps stopping, using x11grab');
    _backend = 'x11grab';
  }

  /// Whether the running part is fine.
  ///
  /// x11grab dies with its window. gsr neither ends nor goes on when its window
  /// was hidden, so its part is ended here.
  Future<bool> _records() async {
    final child = _child;
    if (child == null || !child.running) return false;
    if (_gsrPart == null || await largestWindow(game.pid) == _window) {
      return true;
    }
    await child.stop(_grace);
    return false;
  }

  /// Looks at the recorder once; whether a part is being recorded.
  Future<bool> step() async {
    if (off) return false;
    if (await _records()) return true;
    final first = _parts.isEmpty;
    if (_child != null) {
      say(
        'recorder stopped (the window went away); waiting for it to come back',
      );
      _child = null;
      _countLife();
      _closePart();
    }
    final window = await stableWindow(game, first ? _windowWait : _returnWait);
    if (window == null) {
      if (first) {
        say('no game window found, not recording');
        off = true;
      }
      return false;
    }
    try {
      await _startPart(window);
    } on Exception catch (error) {
      say('not recording: ${reasonOf(error)}');
      off = true;
    }
    return _child != null;
  }

  /// Ends the running part and puts all parts of gsr on the timeline.
  Future<void> stop() async {
    if (_child case final Child child when !await child.stop(_grace)) {
      say(
        'the recorder ignored SIGINT and was killed; the mkv keeps what was '
        'written',
      );
    }
    _closePart();
    for (final name in _ended) {
      try {
        await alignPart(_file(name), first: _firstFrames[name]!, t0: _t0);
      } on Exception catch (error) {
        say('could not align $name to the timeline: ${reasonOf(error)}');
      }
    }
    _ended.clear();
  }
}
